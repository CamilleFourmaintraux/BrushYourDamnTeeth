-- Runs the built Animations Only mod against a mock of the game API.
-- The mock player has no getModData, stats or body damage: touching any of them fails the test.
local base = "dist/BrushYourDamnTeeth_AnimationsOnly/Contents/mods/BYDT_AnimationsOnly/42/media/lua/client/"
package.path = base .. "?.lua;" .. package.path

local function list(t) return { size = function() return #t end, get = function(_, i) return t[i + 1] end } end
local handlers = { inv = {}, world = {} }
Events = {
    OnFillInventoryObjectContextMenu = { Add = function(f) table.insert(handlers.inv, f) end },
    OnFillWorldObjectContextMenu = { Add = function(f) table.insert(handlers.world, f) end },
    OnTick = { Add = function(f) handlers.tick = f end },
}
getText = function(k) return k end
local refreshes = 0
ISInventoryPage = { dirtyUI = function() refreshes = refreshes + 1 end }
getDebug = function() return false end
Metabolics = { LightDomestic = 1 }
luautils = { stringStarts = function(s, p) return s:sub(1, #p) == p end,
             walkAdj = function() end }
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
    return { transfer = true, run = function()
        from.items[item] = nil; to.items[item] = true; item.container = to end }
end
local walkedTo
AdjacentFreeTileFinder = { privTrySquare = function() return true end }
ISWalkToTimedAction = { new = function(_, _, target)
    return { transfer = true, run = function() walkedTo = target end } end }
local queue = {}
ISTimedActionQueue = { add = function(a) table.insert(queue, a) end }
ISToolTip = { new = function() return { initialise = function() end, setName = function() end } end }

local soundOn = true
PZAPI = { ModOptions = {
    create = function() return { addTickBox = function() end } end,
    getOptions = function() return { getOption = function() return { getValue = function() return soundOn end } end } end,
} }

local function container()
    local c = { items = {} }
    function c:contains(i) return self.items[i] == true end
    function c:getFirstTypeRecurse(t) for i in pairs(self.items) do if i.type == t then return i end end end
    return c
end
local function item(t, c)
    local i = { class = "InventoryItem", type = t, container = c }
    function i:getType() return self.type end
    function i:getContainer() return self.container end
    if c then c.items[i] = true end
    return i
end
local inv = container()
-- A character as every client sees it: animation variable and its own sound emitter.
local function character()
    local c = { sounds = {} }
    function c:getVariableString(k) assert(k == "PerformingAction"); return self.performing or "" end
    function c:playSoundLocal(s) table.insert(self.sounds, s); self.playing = s; return s end
    function c:stopOrTriggerSound(s) assert(s == self.playing); self.playing = nil end
    function c:getEmitter() return { isPlaying = function(_, s) return c.playing == s end } end
    function c:getCurrentSquare() return not self.gone end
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
local cupboard, axe = container(), item("Axe", inv)
local brush, paste = item("Toothbrush", cupboard), item("Toothpaste", cupboard)
player.p, player.s = axe, axe
local fired
BYDT.on("brushPerform", function(pl, b, t) fired = pl == player and b == brush and t == paste and player.p == axe end)
local o = menu(handlers.inv, { brush })
assert(#o == 1 and o[1].name == "ContextMenu_BYDT_BrushTeeth")
click(o[1]); assert(#queue == 5)
run(function(a)
    assert(a.anim == "BrushTeeth" and a.model == "BYDT_ToothbrushHand" and a.maxTime == 320)
    assert(a.stopOnWalk == false and a.stopOnRun == true, "brushing allowed while walking by default")
    assert(player.p == brush and player.s == paste and player.playing == "BYDT_Brushing")
    -- The clip ended before the action: it starts again.
    player.playing = nil; handlers.tick(); assert(player.playing == "BYDT_Brushing" and #player.sounds == 2)
end)
assert(player.p == axe and player.s == axe and fired and not player.playing)
assert(cupboard:contains(brush) and cupboard:contains(paste), "nothing used up")
assert(refreshes == 1, "inventory refreshed")

-- Stack entries, finger brushing, and no toothpaste.
o = menu(handlers.inv, { { items = { item("Toothpaste", inv) } } })
assert(#o == 1 and o[1].name == "ContextMenu_BYDT_BrushTeethFinger" and o[1].toolTip)
player.sounds = {}
click(o[1]); run(function(a) assert(a.anim == "BrushTeethFinger" and a.model == nil and player.p == nil) end)
assert(#player.sounds == 0, "no brushing sound without a toothbrush")
assert(player.p == axe)
inv = container(); player.inv = inv; player.p, player.s = nil, nil
local lone = item("Toothbrush", inv)
o = menu(handlers.inv, { lone }); assert(#o == 1 and o[1].notAvailable)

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

-- Multiplayer: every client plays the sound of every brushing character on that character.
local remote = character()
online = { player, remote }
remote.performing = "BrushTeeth"; handlers.tick()
assert(remote.playing == "BYDT_Brushing" and not player.playing, "remote brushing heard")
remote.performing = "BrushTeethFinger"; handlers.tick(); assert(not remote.playing)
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
    w.getSprite = function() return { getProperties = function()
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

print("animations: all checks passed")
