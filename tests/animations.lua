-- The game's Lua (Kahlua) has no next(): make any use of it fail here too.
next = nil
-- Runs the built Animations Only mod against a mock of the game API.
-- The mock player has no getModData, stats or body damage: touching any of them fails the test.
local base = "dist/BrushYourDamnTeeth_AnimationsOnly/Contents/mods/BYDT_AnimationsOnly/42/media/lua/client/"
package.path = base .. "?.lua;" .. package.path

local function list(t) return { size = function() return #t end, get = function(_, i) return t[i + 1] end } end
local handlers = { inv = {}, world = {} }
Events = {
    OnFillInventoryObjectContextMenu = { Add = function(f) table.insert(handlers.inv, f) end },
    OnFillWorldObjectContextMenu = { Add = function(f) table.insert(handlers.world, f) end },
    -- Sounds are checked every few ticks: one test tick stands for that many.
    OnTick = { Add = function(f) handlers.tick = function() for _ = 1, 4 do f() end end end },
}
getText = function(k) return k end
local refreshes = 0
local floorNow
ISInventoryPage = { dirtyUI = function() refreshes = refreshes + 1 end,
                    GetFloorContainer = function() return floorNow end }
getDebug = function() return false end
Metabolics = { LightDomestic = 1 }
luautils = { stringStarts = function(s, p) return s:sub(1, #p) == p end,
             walkAdj = function(_, sq) walkedAdj = sq end }
instanceof = function(o, class) return type(o) == "table" and o.class == class end

local function derive(self, name)
    local o = setmetatable({ Type = name }, self); self.__index = self; return o
end
ISBaseTimedAction = { derive = derive }
function ISBaseTimedAction:new(character)
    local o = setmetatable({}, self); self.__index = self; o.character = character; return o
end
function ISBaseTimedAction:setActionAnim(a) self.anim = a; self.character.performing = a end
function ISBaseTimedAction:setOverrideHandModelsString(m) self.model = m end
function ISBaseTimedAction:perform() self.done = true; self.character.performing = nil end
function ISBaseTimedAction:stop() self.stopped = true; self.character.performing = nil end
package.preload["TimedActions/ISBaseTimedAction"] = function() return true end

ISInventoryTransferAction = {}
function ISInventoryTransferAction:new(_, item, from, to)
    return { transfer = true, to = to, run = function()
        from.items[item] = nil; to.items[item] = true; item.container = to end,
        setAllowMissingItems = function(self, v) self.allowMissing = v end }
end
local walkedTo
AdjacentFreeTileFinder = { privTrySquare = function() return true end }
ISWalkToTimedAction = { new = function(_, _, target)
    return { transfer = true, run = function() walkedTo = target end } end }
local queue = {}
ISTimedActionQueue = { add = function(a) table.insert(queue, a) end,
    addAfter = function(prev, a)
        for i, q in ipairs(queue) do if q == prev then table.insert(queue, i + 1, a); return end end
        error("addAfter: previous action not queued")
    end }
ISToolTip = { new = function() return { initialise = function() end, setName = function() end } end }

local soundOn = true
PZAPI = { ModOptions = {
    create = function() return { addTickBox = function() end } end,
    getOptions = function() return { getOption = function() return { getValue = function() return soundOn end } end } end,
} }

-- A square with just what reach checks need.
local function spot(x, y)
    return { x = x, y = y, getZ = function() return 0 end,
             DistToProper = function(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end }
end
local function container(kind, square)
    local c = { items = {}, kind = kind or "crate" }
    function c:getType() return self.kind end
    function c:getParent() return square and { getSquare = function() return square end } end
    function c:getContainingItem() return nil end
    function c:isInCharacterInventory() return false end
    function c:contains(i) return self.items[i] == true end
    function c:getFirstTypeRecurse(t) for i in pairs(self.items) do if i.type == t then return i end end end
    return c
end
local function item(t, c)
    local i = { class = "InventoryItem", type = t, container = c }
    function i:getType() return self.type end
    function i:getContainer() return self.container end
    function i:getWorldItem() return self.onSquare and { getSquare = function() return i.onSquare end } end
    if c then c.items[i] = true end
    return i
end
local inv = container("none")
-- A character as every client sees it: animation variable and its own sound emitter.
local function character()
    local c = { sounds = {} }
    function c:getVariableString(k) assert(k == "PerformingAction"); return self.performing or "" end
    function c:playSoundLocal(s) table.insert(self.sounds, s); self.playing = s; return s end
    function c:stopOrTriggerSound(s) assert(s == self.playing); self.playing = nil end
    function c:getEmitter() return { isPlaying = function(_, s) return c.playing == s end } end
    function c:getCurrentSquare() if not self.gone then return self.square or true end end
    return c
end
local player = character(); player.inv = inv
function player:getInventory() return self.inv end
function player:getPlayerNum() return 0 end
function player:getPrimaryHandItem() return self.p end
function player:getSecondaryHandItem() return self.s end
function player:setPrimaryHandItem(i) self.p = i end
function player:setSecondaryHandItem(i) self.s = i end
function player:reportEvent() end
function player:setMetabolicTarget() end
function player:faceThisObject(o) self.facing = o end
function player:getVehicle() return self.vehicle end
function player:getSquare() return self.square end
getSpecificPlayer = function() return player end
getNumActivePlayers = function() return 1 end
local online
isClient = function() return online ~= nil end
getOnlinePlayers = function() return online and list(online) end

for _, f in ipairs({ "BYDT_Brush", "BYDT_CheckTeeth", "BYDT_Core", "BYDT_Floss", "BYDT_ModOptions", "BYDT_Sound", "BYDT_TeethAction" }) do
    require(f)
end

local function menu(list, arg)
    local options = {}
    local context = { addOption = function(_, name, target, fn, ...)
        local o = { name = name, target = target, fn = fn, args = { ... }, n = select("#", ...) }
        table.insert(options, o); return o
    end }
    for _, h in ipairs(list) do h(0, context, arg) end
    return options
end
local function click(o) queue = {}; o.fn(o.target, unpack(o.args, 1, o.n)) end
local function run(during)
    for _, a in ipairs(queue) do
        if a.transfer then a.run() else
            assert(a:isValid(), "action should be valid"); a:start(); a:update(); handlers.tick()
            if during then during(a) end
            a:perform(); assert(a.done); handlers.tick()
        end
    end
end

-- Brushing from a cupboard: items come back, hands are restored, hooks fire.
player.square = spot(5, 5)
local cupboard, axe = container("crate", spot(6, 5)), item("Axe", inv)
local brush, paste = item("Toothbrush", cupboard), item("Toothpaste", cupboard)
player.p, player.s = axe, axe
local fired
BYDT.on("brushPerform", function(pl, b, t) fired = pl == player and b == brush and t == paste and player.p == axe end)
local o = menu(handlers.inv, { brush })
assert(#o == 1 and o[1].name == "ContextMenu_BYDT_BrushTeeth")
click(o[1]); assert(#queue == 3, "take, take, brush")
run(function(a)
    assert(a.anim == "BrushTeeth" and a.model == "BYDT_ToothbrushHand" and a.maxTime == 320)
    assert(a.stopOnWalk == false and a.stopOnRun == true, "brushing allowed while walking by default")
    assert(player.p == brush and player.s == paste and player.playing == "BYDT_Brushing")
    -- The clip ended before the action: it starts again.
    player.playing = nil; handlers.tick(); assert(player.playing == "BYDT_Brushing" and #player.sounds == 2)
end)
assert(player.p == axe and player.s == axe and fired and not player.playing)
assert(#queue == 5, "two put-backs queued after brushing")
assert(cupboard:contains(brush) and cupboard:contains(paste), "nothing used up")
assert(refreshes == 1, "inventory refreshed")

-- Stack entries, finger brushing, and no toothpaste.
o = menu(handlers.inv, { { items = { item("Toothpaste", inv) } } })
assert(#o == 1 and o[1].name == "ContextMenu_BYDT_BrushTeethFinger" and o[1].toolTip)
player.sounds = {}
click(o[1]); run(function(a)
    assert(a.anim == "BrushTeethFinger" and a.model == nil and player.p == nil)
    assert(player.playing == "BYDT_BrushingFinger", "finger brushing has its own sound")
end)
assert(player.p == axe)
inv = container("none"); player.inv = inv; player.p, player.s = nil, nil
local lone = item("Toothbrush", inv)
o = menu(handlers.inv, { lone }); assert(#o == 1 and o[1].notAvailable)
-- An upper layer can allow brushing without toothpaste (No New Items does).
BYDT.Core.NO_TOOTHPASTE = { label = "NoPaste", tooltip = "NoPasteTip" }
local noPaste
BYDT.on("brushPerform", function(_, b, t) noPaste = b == lone and t == nil end)
o = menu(handlers.inv, { lone }); assert(#o == 1 and o[1].name == "NoPaste" and not o[1].notAvailable and o[1].toolTip)
click(o[1]); run(function(a) assert(a.anim == "BrushTeeth" and player.p == lone and player.s == nil) end)
assert(noPaste, "brushing without toothpaste reports no toothpaste")
BYDT.Core.NO_TOOTHPASTE = nil; player.sounds = {}; player.p = nil

-- Flossing: sandbox duration, muted sound, then cancelled.
SandboxVars = { BYDT = { FlossActionTime = 50 } }
local floss = item("DentalFloss", inv)
o = menu(handlers.inv, { floss }); assert(#o == 1)
click(o[1]); run(function(a) assert(a.anim == "FlossTeeth" and a.maxTime == 50 and a.stopOnWalk == true) end)
SandboxVars.BYDT.WalkingCancelsBrushing = true
assert(BYDT_BrushTeethAction:new(player, nil, floss).stopOnWalk == true)
assert(#player.sounds == 0, "flossing has no sound")
assert(inv:contains(floss))
player.p = floss; click(o[1]); queue[1]:start(); local before = refreshes; queue[1]:stop()
assert(player.p == floss and queue[1].stopped and refreshes == before + 1, "refresh after cancelling")
inv.items[floss] = nil; assert(not queue[1]:isValid())
-- Cancelled before it started: hands must not be emptied.
player.p = lone; BYDT_FlossTeethAction:new(player, floss):stop(); assert(player.p == lone)

-- From the floor: dropped back through the current floor container, where the player stands.
local oldFloor, here = container("floor"), player.square
floorNow = container("floor")
local brush2, paste2 = item("Toothbrush", oldFloor), item("Toothpaste", oldFloor)
brush2.onSquare, paste2.onSquare = spot(5, 6), spot(5, 6)
click(menu(handlers.inv, { brush2 })[1]); run()
assert(floorNow:contains(brush2) and floorNow:contains(paste2), "put back on the floor")
assert(queue[#queue].allowMissing and queue[#queue].to == floorNow)
-- Walked to the other end of the room while brushing: kept in the inventory.
click(menu(handlers.inv, { brush2 })[1])
run(function() player.square = spot(12, 5) end)
assert(inv:contains(brush2) and inv:contains(paste2) and #queue == 3, "out of reach: kept")
-- Cancelled: nothing is put back.
inv.items[brush2], inv.items[paste2] = nil, nil
cupboard.items[brush2], cupboard.items[paste2], brush2.container, paste2.container = true, true, cupboard, cupboard
player.square = here
click(menu(handlers.inv, { brush2 })[1]); queue[1].run(); queue[2].run(); queue[3]:start(); queue[3]:stop()
assert(inv:contains(brush2) and #queue == 3, "cancelled: kept")
inv.items[brush2], inv.items[paste2] = nil, nil

-- Multiplayer: every client plays the sound of every brushing character on that character.
local remote = character()
online = { player, remote }
remote.performing = "BrushTeeth"; handlers.tick()
assert(remote.playing == "BYDT_Brushing" and not player.playing, "remote brushing heard")
remote.performing = "BrushTeethFinger"; handlers.tick(); assert(remote.playing == "BYDT_BrushingFinger", "switches to the finger sound")
remote.performing = "BrushTeeth"; handlers.tick(); remote.gone = true; online = { player }
handlers.tick(); assert(not remote.playing, "sound stops when the character leaves")
soundOn = false; remote.gone = nil; online = { player, remote }; remote.sounds = {}
handlers.tick(); assert(#remote.sounds == 0, "mod option mutes it")
soundOn = true; handlers.tick(); assert(remote.playing)
soundOn = false; handlers.tick(); assert(not remote.playing, "muting stops a running sound")
online = nil; soundOn = true

-- Checking: hand mirror, then car.
local mirror = item("Mirror", inv)
o = menu(handlers.inv, { mirror }); assert(#o == 1 and o[1].name == "ContextMenu_BYDT_CheckTeeth")
click(o[1]); run(function(a) assert(a.anim == "CheckTeethWithMirror" and player.p == mirror) end)
player.vehicle = {}
assert(#menu(handlers.world, {}) == 0, "no check from inside a car")
player.vehicle = nil

-- Checking: wall mirror and window (off by default).
local grid = {}
local function sq(x, y, room)
    local s = { objects = {}, x = x, y = y, room = room or 1 }
    function s:getX() return self.x end
    function s:getY() return self.y end
    function s:getZ() return 0 end
    function s:getRoomID() return self.room end
    function s:getObjects() return list(self.objects) end
    function s:getS() return grid[self.x .. "," .. (self.y + 1)] end
    function s:getN() return grid[self.x .. "," .. (self.y - 1)] end
    function s:getE() return grid[(self.x + 1) .. "," .. self.y] end
    function s:getW() return grid[(self.x - 1) .. "," .. self.y] end
    grid[x .. "," .. y] = s
    return s
end
getCell = function() return { getGridSquare = function(_, x, y) return grid[x .. "," .. y] end } end
for x = 0, 4 do for y = 0, 4 do sq(x, y, y == 0 and 2 or 1) end end
local square = grid["2,2"]
local function worldObject(class, props, at)
    at = at or square
    local w = { class = class, getSquare = function() return at end }
    table.insert(at.objects, w)
    w.getSprite = function() return { getName = function() return props.name end, getProperties = function()
        return { has = function(_, k) return props[k] ~= nil end, get = function(_, k) return props[k] end } end } end
    return w
end
player.square = square
local window = worldObject("IsoWindow", {})
assert(#menu(handlers.world, { window }) == 0)
SandboxVars.BYDT.WindowReflectionCheckTeeth = true
o = menu(handlers.world, { window }); assert(o[1].name == "ContextMenu_BYDT_CheckTeethWindow")
click(o[1]); run(function() assert(player.facing == window) end)
square.objects = {}
-- A tall mirror on the next square: the click lands in front of it.
local wall = worldObject("IsoObject", { IsMirror = "", Facing = "S" }, grid["3,1"])
o = menu(handlers.world, { worldObject("IsoObject", {}) }); assert(o[1] and o[1].name == "ContextMenu_BYDT_CheckTeethMirror", "neighbour mirror found")
click(o[1]); run(function() assert(player.facing == wall) end)
assert(walkedTo == grid["3,2"], "walks to the square the mirror faces")
-- Same mirror, clicked from the other room behind its wall: ignored.
local other = worldObject("IsoObject", {}, grid["3,0"])
assert(#menu(handlers.world, { other }) == 0, "mirror of another room ignored")
-- Nearest wins, and the clicked square's own mirror is found.
local own = worldObject("IsoObject", { CustomName = "Mirror" }, square)
o = menu(handlers.world, { own }); click(o[1]); run(function() assert(player.facing == own) end)

-- A wall with a decoration hanging on it.
local function decoratedWall(name, at, props)
    local w = worldObject("IsoObject", { name = "walls_interior_house_02_48" }, at)
    local deco = { getName = function() return name end,
                   getProperties = function() return { has = function(_, k) return (props or {})[k] ~= nil end,
                                                        get = function(_, k) return (props or {})[k] end } end }
    w.getAttachedAnimSprite = function() return list({ { getParentSprite = function() return deco end } }) end
    return w
end
player.getCurrentSquare = function(self) return self.square end

-- The tall mirror walls_decoration_01_8 faces east from the west wall of 1,1. The click
-- lands behind the wall, in the other room; the player stands in the mirror's room.
for _, s2 in pairs(grid) do s2.objects = {} end
local tall = decoratedWall("walls_decoration_01_8", grid["1,1"])
o = menu(handlers.world, { worldObject("IsoObject", {}, grid["0,0"]) })
assert(o[1] and o[1].name == "ContextMenu_BYDT_CheckTeethMirror", "tall mirror found from behind its wall")
walkedTo = nil
click(o[1]); run(function() assert(player.facing == tall) end)
assert(walkedTo == grid["1,1"], "stands on the tall mirror's own square")
player.square = grid["4,0"]
assert(#menu(handlers.world, { worldObject("IsoObject", {}, grid["0,0"]) }) == 0, "not from another room")
player.square = square
-- Facing south (walls_decoration_01_9): also looked into from its own square.
for _, s2 in pairs(grid) do s2.objects = {} end
decoratedWall("walls_decoration_01_9", grid["2,1"])
walkedTo = nil
o = menu(handlers.world, { worldObject("IsoObject", {}, grid["2,2"]) }); click(o[1]); run()
assert(walkedTo == grid["2,1"])

-- Any other wall mirror keeps the rules it had: no player-room shortcut, and the
-- character walks next to the wall as before (the bug of the first attempt).
for _, s2 in pairs(grid) do s2.objects = {} end
local plain = decoratedWall("walls_decoration_01_40", grid["1,1"], { IsMirror = "", Facing = "E" })
assert(#menu(handlers.world, { worldObject("IsoObject", {}, grid["0,0"]) }) == 0, "plain mirror not found from behind its wall")
walkedTo, walkedAdj = nil, nil
o = menu(handlers.world, { worldObject("IsoObject", {}, grid["1,2"]) }); click(o[1]); run()
assert(walkedTo == nil and walkedAdj == grid["1,1"], "plain wall mirror: same walk as before")

-- An upper layer makes the character say what they see: the action waits for the
-- words, lasts as long as it takes to say them, and the last one goes with it.
do
    BYDT.Core.CHECK_TEETH_SPEAKS = true
    getTimestampMs = function() return 0 end
    local halos = {}
    player.setHaloNote = function(_, text) table.insert(halos, text) end
    local started
    BYDT.on("checkStart", function(_, a) started = a end)
    local delta = 0
    local a = BYDT_CheckTeethAction:new(player, nil, nil)
    assert(a.maxTime == -1, "length unknown until the words are")
    a.action = { setTime = function(_, t) a.javaTime = t end, getJobDelta = function() return delta end }
    a.getJobDelta = function() return delta end
    a:start()
    assert(started == a, "upper layer asked when the check starts")
    local short, long = "Fine.", string.rep("x", 200)
    assert(a:speak({ short, long }) == true)
    local expected = BYDT_CheckTeethAction.speechTime(short) + BYDT_CheckTeethAction.speechTime(long)
    assert(a.maxTime == expected and a.javaTime == expected, "lasts as long as the words")
    assert(halos[1] == short, "first line said at once")
    delta = 0.5; a:update(); assert(halos[2] == long, "next line when its turn comes")
    a:update(); assert(#halos == 2)
    a:perform(); assert(halos[3] == "", "the last line goes with the action")
    assert(a:speak({ "late" }) == false, "an ended check doesn't speak")
    -- Too few words: at least the sandbox duration.
    local b = BYDT_CheckTeethAction:new(player, nil, nil)
    b.action = { setTime = function() end }
    b.getJobDelta = function() return 0 end
    b:start(); b:speak({ "Ok." })
    assert(b.maxTime == 160, "never shorter than the sandbox duration")
    BYDT.Core.CHECK_TEETH_SPEAKS = false
end

print("animations: all checks passed")
