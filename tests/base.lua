-- The game's Lua (Kahlua) has no next(): make any use of it fail here too.
next = nil
-- Runs the built Brush Your Damn Teeth (full) mod: its own rules and server, and saves from 1.x.
-- Run after `python3 build.py`:  luajit tests/base.lua
local media = "dist/BrushYourDamnTeeth/Contents/mods/BrushYourDamnTeeth/42/media/lua/"
package.path = media .. "shared/?.lua;" .. media .. "server/?.lua;" .. package.path

local failures = 0
local function check(cond, what)
    if not cond then failures = failures + 1; print("FAIL: " .. what) end
end
local function near(a, b) return math.abs(a - b) < 1e-6 end
local function list(t) return { size = function() return #t end, get = function(_, i) return t[i + 1] end } end

-- ------------------------------------------------------------ game mock
local hours, nights = 100, 4
local randValue = 0
local mp = false
local sent, synced = {}, {}
local function noop() end
local events = {}
Events = setmetatable({}, { __index = function(_, name)
    return { Add = function(f) events[name] = events[name] or {}; table.insert(events[name], f) end,
             Remove = function(f)
                 local list = events[name] or {}
                 for i = #list, 1, -1 do if list[i] == f then table.remove(list, i) end end
             end }
end })
local timeOfDay = 12
getGameTime = function() return { getWorldAgeHours = function() return hours end,
                                  getNightsSurvived = function() return nights end,
                                  getTimeOfDay = function() return timeOfDay end } end
ZombRand = function(a, b)
    if b == nil then return 0 end
    return math.floor(randValue * (b - a)) + a
end
isClient = function() return false end
isServer = function() return mp end
isMultiplayer = function() return mp end
getDebug = function() return true end
SandboxVars = { BYDT = {} }
sendServerCommand = function(player, module, command, args) table.insert(sent, { command, args }) end
syncPlayerStats = function(_, mask) table.insert(synced, mask) end
syncBodyPart = function() table.insert(synced, "body") end
sendRemoveItemFromContainer = noop
sendAddItemToContainer = noop
addXp = noop
CharacterStat = { UNHAPPINESS = { name = "unhappy", getMaximumValue = function() return 100 end },
                  STRESS = { name = "stress", getMaximumValue = function() return 1 end } }
CharacterStat.ORDERED_STATS = { CharacterStat.STRESS, CharacterStat.UNHAPPINESS }
BodyPartType = { Head = "Head", Torso_Upper = "Torso", ToIndex = function(p) return p == "Head" and 0 or 1 end }
Perks = { Doctor = "Doctor" }
Fluid = { Water = "Water", TaintedWater = "TaintedWater" }
instanceof = function() return false end
getCell = function() return { getGridSquare = function() return nil end } end

local function item(kind, fields)
    local it = { kind = kind, id = math.random(1, 1e6), cond = 60, condMax = 60, uses = 1 }
    for k, v in pairs(fields or {}) do it[k] = v end
    function it:getID() return self.id end
    function it:getType() return self.kind end
    -- Like the game: whole doses only (uses is the fraction left, doses = 1/UseDelta).
    it.doses = it.doses or 1000
    function it:getMaxUses() return self.doses end
    function it:getCurrentUses() return math.floor(self.uses * self.doses + 0.5) end
    function it:setCurrentUses(n) self.uses = n / self.doses end
    function it:getCurrentUsesFloat() return self.uses end
    function it:setUsedDelta(v) self.uses = math.floor(v * self.doses + 0.5) / self.doses end
    it.weight = it.weight or 0.8
    function it:getActualWeight() return self.weight end
    function it:setActualWeight(w) self.weight = w end
    function it:getUseDelta() return 0.2 end
    function it:getCondition() return self.cond end
    function it:getConditionMax() return self.condMax end
    function it:setCondition(v) self.cond = v end
    function it:syncItemFields() self.synced = true end
    function it:getContainer() return self.container end
    it.md = {}
    function it:getModData() return self.md end
    if fields and (fields.water or fields.spirit) then
        local fc = { amount = fields.water or fields.amount }
        function fc:isEmpty() return self.amount <= 0 end
        function fc:contains(f) return fields.water ~= nil and f == Fluid.Water end
        function fc:getPrimaryFluid()
            return { getFluidTypeString = function() return fields.spirit or "Water" end }
        end
        function fc:getAmount() return self.amount end
        function fc:adjustAmount(v) self.amount = v end
        it.fc = fc
        function it:getFluidContainer() return fc end
    end
    return it
end

local function newPlayer()
    local p = { md = {}, items = {}, unhappy = 0, stress = 0, pain = 0, firstAid = 0 }
    local inv = { owner = p }
    function inv:getItemWithIDRecursiv(id)
        for _, it in ipairs(p.items) do if it.id == id then return it end end
    end
    function inv:Remove(it)
        for i, x in ipairs(p.items) do if x == it then table.remove(p.items, i) end end
        it.container = nil
    end
    function inv:AddItem(t) local it = item(t); it.container = inv; table.insert(p.items, it); return it end
    function inv:getItems() return list(p.items) end
    function inv:getFirstTypeRecurse(t)
        for _, it in ipairs(p.items) do if it.kind == t then return it end end
    end
    p.inv = inv
    local head = {}
    function head:getAdditionalPain() return p.pain end
    function head:setAdditionalPain(v) p.pain = v end
    local stats = {}
    function stats:add(stat, v) if stat == CharacterStat.STRESS then p.stress = p.stress + v else p.unhappy = p.unhappy + v end end
    function stats:get(stat) return stat == CharacterStat.STRESS and p.stress or p.unhappy end
    function p:getModData() return self.md end
    function p:getInventory() return inv end
    function p:getStats() return stats end
    function p:getBodyDamage() return { getBodyPart = function() return head end } end
    function p:getPerkLevel() return self.firstAid end
    function p:getCurrentSquare() return nil end
    function p:getXp() return { AddXP = noop } end
    function p:isDead() return false end
    function p:Kill() self.killed = true end
    nextOnlineId = (nextOnlineId or 100) + 1
    local onlineId = nextOnlineId
    function p:getOnlineID() return onlineId end
    return p
end
function newPlayer_give(p, kind, fields)
    local it = item(kind, fields); it.container = p.inv; table.insert(p.items, it); return it
end

ISTakePillAction = { start = function() end, complete = function() return true end }
ISEatFoodAction = { start = function() end, complete = function() return true end }
local onlinePlayers = {}
IsoPlayer = { getPlayers = function() return list(onlinePlayers) end }
getOnlinePlayers = function() return list(onlinePlayers) end

require "BYDT_Config"
require "BYDT_Rules"
require "BYDT_Server"
require "BYDT_ServerTicks"
require "BYDT_BaseRules"
require "BYDT_BaseServer"
local R, C, S = BYDT.Rules, BYDT.Config, BYDT.Server
local notes = {}
BYDT.Client = { receive = function(_, command, args)
    if command == "note" then table.insert(notes, args.key) end
end }
local function fire(name) for _, f in ipairs(events[name] or {}) do f() end end
local function seq(values) local i = 0; return function() i = i + 1; return values[i] or values[#values] end end

local function lastNote() return notes[#notes] end

-- ------------------------------------------------------------ saves from 1.x
do -- 1.8 kept the lethal drain as floors; the new drain reads ceilings
    local old = {
        dentalHygiene = 0.4, infectionStage = 4, infectionStageTime = 50,
        infectionDrain = { phase = 2, floors = { [0] = 30, [1] = 60 }, base = { [0] = 100 } },
        infectionHeadFloor = 25, infectionHeadBaseline = 100,
        infectionUsedMouthwash = true, infectionMouthwashCount = 3, infectionLastMouthwash = 40,
        mouthwashDay = 3, mouthwashGainToday = 0.04, lastBrushDay = 3, infectionGoodDays = 2,
        _savedPrimary = "x", _savedSecondary = "y", _savedTwoHanded = false,
        phantomPhase = "peak", lastPickTime = 30,
    }
    R.migrate(old)
    local drain = old.infectionDrain
    check(type(drain.ceilings) == "table" and drain.ceilings["0"] == 30 and drain.ceilings["1"] == 60
          and drain.phase == 2 and drain.floors == nil, "old drain floors become ceilings")
    check(old.infectionHeadFloor == nil and old.infectionHeadBaseline == nil, "old head fields cleared")
    check(old.infectionMouthwashStage == 4 and old.infectionUsedMouthwash == nil
          and old.infectionMouthwashCount == nil, "mouthwash use carried to the current stage")
    check(old.lastBrushDay == nil and old._savedPrimary == nil and old.infectionGoodDays == nil, "obsolete fields cleared")
    check(old.infectionLastMouthwash == 40 and old.mouthwashGainToday == 0.04 and old.lastPickTime == 30,
          "mouthwash and toothpick timers kept")
    R.migrate(old)
    check(old.infectionDrain.ceilings["0"] == 30, "migrating twice changes nothing")

    local headOnly = { infectionStage = 4, infectionHeadFloor = 20 }
    R.migrate(headOnly)
    check(headOnly.infectionDrain and headOnly.infectionDrain.ceilings["0"] == 20, "1.7 head floor kept as a ceiling")
    local broken = { infectionDrain = "?" }
    R.migrate(broken)
    check(broken.infectionDrain == nil, "a damaged drain is dropped")

    -- A 1.8 character on the server: no error on the first minutes.
    local p = newPlayer()
    p.md.BrushYourDamnTeeth = { dentalHygiene = 0.3, infectionStage = 4, infectionStageTime = hours - 1,
                                infectionDrain = { phase = 1, floors = { [0] = 50 } }, lastBrushTime = hours - 5 }
    local parts = {}
    for i = 1, 3 do
        local part = { hp = 100 }
        function part:getHealth() return self.hp end
        function part:SetHealth(v) self.hp = v end
        parts[i] = part
    end
    local body = p.getBodyDamage(p)
    body.getBodyParts = function() return list(parts) end
    p.getBodyDamage = function() return body end
    onlinePlayers = { p }
    local ok, err = pcall(function()
        S.ensure(p)
        fire("EveryOneMinute"); fire("EveryTenMinutes"); fire("EveryHours")
    end)
    check(ok, "1.8 save runs the ticks without error: " .. tostring(err))
    check(parts[1].hp <= 50, "the old head ceiling still holds")
    onlinePlayers = {}
end

-- ------------------------------------------------------------ toothpick
do
    local p = newPlayer()
    local pick = newPlayer_give(p, "Toothpick", { cond = 100, condMax = 100 })
    local d = S.ensure(p)
    d.dentalHygiene = 0.5
    S.pick(p, { item = pick.id })
    check(near(d.dentalHygiene, 0.502) and lastNote() == "UI_BYDT_Pick_NoEffect",
          "no chewed meal: a toothpick is almost useless")
    check(#p.items == 0, "a toothpick is used up (1 use by default)")
    S.ate(p, 1, false, false)
    check(not R.pickAfterMeal(S.ensure(p), hours), "soup leaves nothing to pick")
    hours = hours + 1
    S.ate(p, 1, false, true)
    hours = hours + 2
    d = S.ensure(p)
    d.dentalHygiene = 0.5
    local p2 = newPlayer_give(p, "Toothpick", { cond = 100, condMax = 100 })
    S.pick(p, { item = p2.id })
    check(near(d.dentalHygiene, 0.52) and d.lastPickTime == hours and lastNote() == "UI_BYDT_Pick_Done",
          "within 3 h of a chewed meal: full gain")
    local again = newPlayer_give(p, "Toothpick", { cond = 100, condMax = 100 })
    S.pick(p, { item = again.id })
    check(near(d.dentalHygiene, 0.522) and lastNote() == "UI_BYDT_Pick_NoEffect", "once per meal")
    S.ate(p, 1, false, true)
    hours = hours + 3.5
    check(not R.pickAfterMeal(d, hours), "too long after the meal")
    hours = hours - 6
    check(d.lastFlossTime == nil, "picking doesn't count as flossing")
end

-- ------------------------------------------------------------ floss variants
do
    local p = newPlayer()
    local floss = newPlayer_give(p, "MakeshiftDentalFloss")
    local d = S.ensure(p)
    d.dentalHygiene = 0.5
    S.floss(p, { floss = floss.id })
    check(near(d.dentalHygiene, 0.54), "makeshift floss gain")
    check(floss:getCurrentUses() == 800, "makeshift floss: 5 uses")
    local h = newPlayer_give(p, "HomemadeDentalFloss")
    d.lastFlossTime = nil
    S.floss(p, { floss = h.id })
    check(near(d.dentalHygiene, 0.60) and h:getCurrentUses() == 900, "homemade floss: gain and 10 uses")
    local v = newPlayer_give(p, "DentalFloss")
    d.lastFlossTime = nil
    S.floss(p, { floss = v.id })
    check(near(d.dentalHygiene, 0.68), "store floss unchanged")
end

-- ------------------------------------------------------------ mouthwash
do
    local p = newPlayer()
    local wash = newPlayer_give(p, "Mouthwash", { doses = 20 })
    local d = S.ensure(p)
    d.dentalHygiene = 0.5
    S.mouthwash(p, { item = wash.id })
    check(near(d.dentalHygiene, 0.56) and lastNote() == "UI_BYDT_Mouthwash_DoneMinty", "a rinse adds its gain")
    check(wash.md.BYDT_owed > 0, "a rinse uses the bottle (25 rinses in 20 doses)")
    S.mouthwash(p, { item = wash.id })
    check(near(d.dentalHygiene, 0.56) and lastNote() == "UI_BYDT_Mouthwash_NoEffect", "once a day")
    nights = nights + 1
    S.mouthwash(p, { item = wash.id })
    check(near(d.dentalHygiene, 0.62), "again the next day")
    nights = nights - 1

    -- Infection: a rinse heals, again only after the cooldown, and lifts the moderate cap.
    d.infectionStage, d.infectionHealing = 2, 0
    d.infectionLastMouthwash, d.infectionMouthwashStage = nil, nil
    check(R.healCap(d) == C.infection.capModerateWithoutMouthwash, "moderate infection capped without mouthwash")
    S.mouthwash(p, { item = wash.id })
    check(near(d.infectionHealing, 0.5) and lastNote() == "UI_BYDT_Infection_mouthwash_effective", "rinse heals")
    check(R.healCap(d) == math.huge, "no cap once rinsed at this stage")
    S.mouthwash(p, { item = wash.id })
    check(near(d.infectionHealing, 0.5) and lastNote() == "UI_BYDT_Infection_mouthwash_ineffective", "cooldown")
    d.infectionStage = 3
    d.infectionUsedAntibiotics = true
    check(R.healCap(d) == C.infection.capWithoutAntibiotics, "a new stage needs mouthwash again")
    hours = hours + 5
    S.mouthwash(p, { item = wash.id })
    check(R.healCap(d) == math.huge, "severe: mouthwash and antibiotics lift the cap")
    hours = hours - 5
end

-- ------------------------------------------------------------ charcoal toothpaste
do
    local p = newPlayer()
    local brush = newPlayer_give(p, "Toothbrush")
    local paste = newPlayer_give(p, "ImprovisedToothpaste")
    S.ensure(p)
    S.brush(p, { brush = brush.id, paste = paste.id })
    check(p.unhappy >= 5 and p.unhappy < 15, "charcoal paste spoils the mood a little")
    check(paste:getCurrentUses() == 975, "charcoal paste: 40 uses")

    -- Raw charcoal (a substitute) is much worse; real toothpaste costs nothing.
    local p2 = newPlayer()
    newPlayer_give(p2, "WaterBottle", { water = 1 })
    local coal = newPlayer_give(p2, "Charcoal")
    S.ensure(p2)
    S.brush(p2, { paste = coal.id })
    check(p2.unhappy >= 15, "brushing with raw charcoal tastes awful")
    local p3 = newPlayer()
    local real = newPlayer_give(p3, "Toothpaste")
    S.ensure(p3)
    S.brush(p3, { paste = real.id })
    check(p3.unhappy == 0, "toothpaste: no unhappiness")
end

-- ------------------------------------------------------------ mouthwash tiers
do
    local p = newPlayer()
    local salt = newPlayer_give(p, "ImprovisedMouthwash", { doses = 20 })
    local d = S.ensure(p)
    d.dentalHygiene = 0.5
    S.mouthwash(p, { item = salt.id })
    check(near(d.dentalHygiene, 0.53) and p.unhappy == 3, "salt water: small gain, tastes bad")

    local p2 = newPlayer()
    local vodka = newPlayer_give(p2, "Vodka", { spirit = "Vodka", amount = 0.5 })
    local water = newPlayer_give(p2, "WaterBottle", { water = 1 })
    d = S.ensure(p2)
    d.dentalHygiene = 0.5
    S.mouthwash(p2, { item = water.id, swig = true })
    check(near(d.dentalHygiene, 0.5) and water.fc.amount == 1, "water isn't a spirit")
    S.mouthwash(p2, { item = vodka.id, swig = true })
    check(near(d.dentalHygiene, 0.52) and near(vodka.fc.amount, 0.45) and p2.unhappy == 15,
          "a swig of vodka: a little hygiene, 50 ml, awful taste")
    check(lastNote() == "UI_BYDT_Mouthwash_Done", "spirits aren't minty")
    check(R.mouthwashValue(d, R.today(getGameTime())) == 0, "a weak rinse uses up the day too")
    d.infectionStage, d.infectionHealing = 2, 0
    hours = hours + 5
    S.mouthwash(p2, { item = vodka.id, swig = true })
    check(near(d.infectionHealing, 0.25) and lastNote() == "UI_BYDT_Infection_mouthwash_effective",
          "spirits help an infection half as much")
    hours = hours - 5
end

-- ------------------------------------------------------------ filling
do
    check(R.OPS.fill and R.opAllowed({ cavityStage = 2 }, "fill") and R.opAllowed({ cavityStage = 3 }, "fill")
          and not R.opAllowed({ cavityStage = 1 }, "fill") and not R.opAllowed({ cavityStage = 4 }, "fill"),
          "fill is for stages 2 and 3")
    check(R.checkAdvice({ cavityStage = 2 }) == "cavityFill" and R.checkAdvice({ cavityStage = 4 }) == "cavityExtract",
          "advice points to filling")
    local p = newPlayer()
    p.firstAid = 10
    local d = S.ensure(p)
    d.cavityStage, d.cavityStageTime = 2, hours
    C.ops.requireMirror = false
    S.Ops = S.Ops
    local drill = newPlayer_give(p, "DentalDrill", { cond = 40, condMax = 40 })
    local dressing = newPlayer_give(p, "AlcoholWipes")
    S.op(p, { op = "fill", tool = drill.id, disinfection = dressing.id })
    check(lastNote() == "Tooltip_BYDT_Op_NeedFillItems" and d.cavityStage == 2, "fill needs filler and cement")
    local filler = newPlayer_give(p, "ToothFiller", { cond = 40, condMax = 40 })
    local cement = newPlayer_give(p, "ToothCement", { doses = 20 })
    dressing = newPlayer_give(p, "AlcoholWipes")
    randValue = 0.5
    S.op(p, { op = "fill", tool = drill.id, disinfection = dressing.id })
    check(d.cavityStage == 0, "a filled cavity is gone: " .. tostring(lastNote()))
    check(drill.cond == 39 and filler.cond == 39 and cement:getCurrentUses() == 19, "drill, filler and cement used")
    check(string.find(lastNote() or "", "^UI_BYDT_Fill_") ~= nil, "fill message: " .. tostring(lastNote()))
end

-- ------------------------------------------------------------ disinfection, 1.x's five choices
do
    local saved = C.ops.disinfection
    SandboxVars.BYDT.OpDisinfection = 4
    C.load()
    check(C.ops.disinfection == "mouthwash", "choice 4 is mouthwash only, as in 1.x: " .. tostring(C.ops.disinfection))
    SandboxVars.BYDT.OpDisinfection = 5
    C.load()
    check(C.ops.disinfection == "any", "choice 5 is any, as in 1.x")
    SandboxVars.BYDT.OpDisinfection = 3
    C.load()
    check(C.ops.disinfection == "liquid", "choice 3 is still liquid")
    SandboxVars.BYDT.OpDisinfection = nil
    C.load()
    local p = newPlayer()
    local wipes, homemade = newPlayer_give(p, "AlcoholWipes"), newPlayer_give(p, "HomemadeMouthwash")
    local improvised = newPlayer_give(p, "ImprovisedMouthwash")
    check(S.isDisinfection(homemade, "mouthwash") and S.isDisinfection(improvised, "mouthwash")
          and not S.isDisinfection(wipes, "mouthwash") and not S.isDisinfection(nil, "mouthwash"),
          "mouthwash only takes any mouthwash and nothing else")
    check(S.isDisinfection(homemade, "liquid") and S.isDisinfection(wipes, "any") and S.isDisinfection(homemade, "any"),
          "the other choices still work")
    C.ops.disinfection = saved
end

-- ------------------------------------------------------------ no teeth left
do
    local p = newPlayer()
    local d = S.ensure(p)
    d.teethPulled, d.dentalHygiene = C.totalTeeth, 0.5
    local pick = newPlayer_give(p, "Toothpick", { cond = 100, condMax = 100 })
    local floss = newPlayer_give(p, "HomemadeDentalFloss")
    S.pick(p, { item = pick.id })
    S.floss(p, { floss = floss.id })
    check(d.dentalHygiene == 0.5 and #p.items == 2 and floss:getCurrentUses() == 1000,
          "no teeth: toothpicks and floss do nothing and aren't used")
end

if failures == 0 then print("base: all checks passed") else print("base: " .. failures .. " failure(s)"); os.exit(1) end
