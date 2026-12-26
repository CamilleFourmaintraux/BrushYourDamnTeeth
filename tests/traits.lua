next = nil
-- Brush Your Damn Teeth - Traits, run on Only Vanilla Items (the smallest edition with gameplay).
-- Run after `python3 build.py`:  luajit tests/traits.lua
local media = "dist/BrushYourDamnTeeth_OnlyVanillaItems/Contents/mods/BYDT_NoNewItems/42/media/lua/"
local traitsMedia = "dist/BrushYourDamnTeeth_Traits/Contents/mods/BYDT_Traits/42/media/"
package.path = media .. "shared/?.lua;" .. media .. "server/?.lua;" .. traitsMedia .. "lua/shared/?.lua;" .. traitsMedia .. "lua/server/?.lua;" .. package.path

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


-- ------------------------------------------------------------ traits
CharacterTrait = { register = function(id) return id end, SMOKER = "base:smoker", BRAWLER = "base:brawler" }
CharacterProfession = { register = function(id) return id end }
dofile(traitsMedia .. "registries.lua")
local function withTraits(p, ...)
    p.traits = {}
    for _, t in ipairs({ ... }) do p.traits[t] = true end
    function p:hasTrait(t) return self.traits[t] == true end
    function p:isAsleep() return self.asleep == true end
    return p
end

require "BYDT_Config"
require "BYDT_Rules"
require "BYDT_Server"
require "BYDT_ServerTicks"
require "BYDT_TraitsServer"
local R, C, S, T = BYDT.Rules, BYDT.Config, BYDT.Server, BYDT.Traits
local notes = {}
BYDT.Client = { receive = function(_, command, args)
    if command == "note" then table.insert(notes, args.key) end
end }
local function lastNote() return notes[#notes] end
local function fresh(...)
    local p = withTraits(newPlayer(), ...)
    table.insert(onlinePlayers, p)
    return p, S.ensure(p)
end

-- Starting hygiene and teeth.
randValue = 0.5
local _, plain = fresh()
local _, good = fresh("BYDT:goodbrusher")
check(good.dentalHygiene == C.hygieneTiers.pristine, "good brusher starts pristine")
local _, goodSmoker = fresh("BYDT:goodbrusher", "base:smoker")
check(near(goodSmoker.dentalHygiene, C.hygieneTiers.healthy), "good brusher who smokes starts healthy")
local _, badSmoker = fresh("BYDT:badbrusher", "base:smoker")
check(near(badSmoker.dentalHygiene, C.hygieneTiers.bad), "bad brusher who smokes starts bad: " .. badSmoker.dentalHygiene)
local _, smoker = fresh("base:smoker")
check(near(smoker.dentalHygiene, plain.dentalHygiene - 0.2), "a smoker starts one level lower")
local _, brawler = fresh("base:brawler")
check(brawler.teethPulled == (plain.teethPulled or 0) + 1, "a brawler lost a tooth")
for _, r in ipairs({ 0, 0.5, 0.9999 }) do
    randValue = r
    local _, old = fresh("BYDT:toothless", "base:brawler")
    local left = C.totalTeeth - old.teethPulled
    check(left >= 0 and left <= 15 and R.toothless(old) or left == 0, "few teeth left: 0 to 15 left, got " .. left)
end
randValue = 0.9999
check(T.toothlessTeethLeft(C, function() return 0.9999 end) == 15, "at most 15 teeth left with 32 and 50 %")
check(T.toothlessTeethLeft(C, function() return 0 end) == 0, "can be none left")
-- Start effects happen once: a character seen again keeps their state.
local pGood, dGood = fresh("BYDT:goodbrusher")
dGood.dentalHygiene = 0.3
S.ensure(pGood)
check(dGood.dentalHygiene == 0.3, "start effects apply only once")

-- Hygiene loss: by mouth state each day, and by food.
local function dayLoss(...)
    local p, d = fresh(...)
    d.dentalHygiene, d.lastRolloverDay, d.worstLevelToday = 0.5, nights - 1, 4
    S.ensure(p)
    R.rollover(d, nights)
    return 0.5 - d.dentalHygiene
end
local base = dayLoss()
check(base > 0 and near(dayLoss("BYDT:goodbrusher"), base * 0.75), "good brusher loses 25 % less")
check(near(dayLoss("BYDT:badbrusher"), base * 1.25), "bad brusher loses 25 % more")
check(near(C.declinePerMouthLevel[4], base), "the rules are put back after")
local function foodLoss(sugary, ...)
    local p, d = fresh(...)
    d.dentalHygiene = 0.5
    S.ate(p, 1, sugary)
    return 0.5 - d.dentalHygiene
end
local sweet = foodLoss(true)
check(sweet > 0 and near(foodLoss(true, "BYDT:sweettooth"), math.min(sweet * 2, C.food.dailyCap > 0 and C.food.dailyCap or 1)),
      "sweet tooth: sugar hurts twice as much")
check(near(foodLoss(false, "BYDT:sweettooth"), foodLoss(false)), "sweet tooth: other food the same")

-- Flossing.
local function flossGain(...)
    local p, d = fresh(...)
    d.dentalHygiene = 0.5
    R.flossWith(d, hours, 0.02)
    return d.dentalHygiene - 0.5
end
check(near(flossGain("BYDT:meticulousflosser"), flossGain() * 1.5), "meticulous flosser gains 50 % more")
check(near(flossGain("BYDT:negligentflosser"), flossGain() * 0.5), "negligent flosser gains half")

-- Cavities and infections.
local function cavityStarts(r, ...)
    local p, d = fresh(...)
    d.dentalHygiene, d.lastDayGood, d.lastDentalCheck = 0, false, nil
    return R.cavityRisk(d, hours, function() return r end)
end
local chance = C.cavity.chance
check(not cavityStarts(chance * 0.7, "BYDT:strongteeth") and cavityStarts(chance * 0.5, "BYDT:strongteeth"),
      "strong teeth: fewer cavities")
check(cavityStarts(chance * 1.4, "BYDT:weakenamel") and not cavityStarts(chance * 1.4), "weak enamel: more cavities")
check(C.cavity.chance == chance, "cavity chance put back")
do
    local p, d = fresh("BYDT:strongteeth")
    d.cavityStage, d.cavityStageTime = 1, hours - C.cavity.stageHours * 1.2
    check(R.cavityProgress(d, hours) == nil, "strong teeth: a cavity gets worse more slowly")
    local p2, d2 = fresh("BYDT:weakenamel")
    d2.cavityStage, d2.cavityStageTime = 1, hours - C.cavity.stageHours * 0.8
    check(R.cavityProgress(d2, hours) == "advanced", "weak enamel: a cavity gets worse faster")
end

-- Operations: odds for the dentist and the dentophobe.
check(T.opBonus({ dentist = true }, false) == T.DENTIST_SELF and T.opBonus({ dentist = true }, true) == T.DENTIST_OTHER,
      "dentist bonus, bigger on someone else")
check(T.opBonus({ dentophobia = true }, false) < 0, "dentophobe: worse on yourself")
do
    local function withProfession(name)
        local p = withTraits({})
        function p:getDescriptor() return { getCharacterProfession = function() return name end } end
        return p
    end
    check(T.flags(withProfession("BYDT:dentist")).dentist == true, "the Dentist profession gives its bonus, without a trait")
    check(not T.flags(withProfession("base:doctor")).dentist, "another profession is not a dentist")
    check(not T.flags(withTraits({})).dentist, "no descriptor: not a dentist")
    check(BYDTTraitsRegistry.dentist == nil, "no Dentist trait")
end
do
    local seen
    local baseResult = R.opResult
    local spy = function(op, firstAid, random, bonus) seen = bonus; return 0.6 end
    -- Inner rule seen through the wrapper.
    local surgeon = withTraits(newPlayer(), "BYDT:dentophobia")
    table.insert(onlinePlayers, surgeon)
    S.op(surgeon, { op = "scrape", targetId = 5 })
    check(lastNote() == "UI_BYDT_Traits_PhobiaNoOther", "a dentophobe can't operate on someone else")
    S.opAsk(surgeon, { op = "scrape", targetId = 5 })
    check(lastNote() == "UI_BYDT_Traits_PhobiaNoOther", "nor ask to")
end

-- Teeth grinding: asleep and stressed, then a sore jaw on waking.
do
    local p, d = fresh("BYDT:teethgrinder")
    d.dentalHygiene = 0.5
    p.asleep, p.stress = true, 0.8
    T.grindTick(p)
    check(near(d.dentalHygiene, 0.49), "grinding lowers hygiene")
    p.asleep = false
    T.grindTick(p)
    check(lastNote() == "UI_BYDT_Traits_GrinderJaw" and p.pain >= T.GRIND_PAIN, "sore jaw on waking")
    local q, e = fresh()
    e.dentalHygiene = 0.5
    q.asleep, q.stress = true, 0.8
    T.grindTick(q)
    check(e.dentalHygiene == 0.5, "no grinding without the trait")
end

-- Sandbox page: costs and effects.
check(T.cost("goodbrusher") == 3 and T.cost("badbrusher") == -3 and T.cost("toothless") == -8, "default costs, game's signs")
check(T.keyOf("BYDT:dentophobia") == "dentophobia" and T.keyOf("base:smoker") == nil, "our traits are recognised")
SandboxVars.BYDTTraits = { GoodBrusherPoints = 5, BadBrusherPoints = 4, GoodBrusherStart = 2, SmokerLevelsLower = 2,
                           BrawlerTeethMissing = 3, FewTeethLeftMin = 4, FewTeethLeftMax = 6, DentistSelfBonus = 20,
                           DentophobiaCanOperateOthers = true, NegligentFlosserGain = 0.25, TeethGrinderStress = 90 }
T.load()
check(T.cost("goodbrusher") == 5 and T.cost("badbrusher") == -4, "costs from the sandbox")
check(T.DENTIST_SELF == 0.20 and T.FLOSS.negligentflosser == 0.25 and T.GRIND_STRESS == 0.9, "effects from the sandbox")
check(not T.blocksOperatingOthers({ dentophobia = true }), "a dentophobe may operate on others if allowed")
do
    local _, d = fresh("BYDT:goodbrusher", "base:smoker")
    check(near(d.dentalHygiene, C.hygieneTiers.healthy - 0.4), "sandbox start level and smoker levels")
    local _, b = fresh("base:brawler")
    check(b.teethPulled == 3, "sandbox brawler teeth")
    for _, r in ipairs({ 0, 0.9999 }) do
        randValue = r
        local _, o = fresh("BYDT:toothless")
        local left = C.totalTeeth - o.teethPulled
        check(left >= 4 and left <= 6, "sandbox few teeth left range: " .. left)
    end
end

if failures == 0 then print("traits: all checks passed") else print("traits: " .. failures .. " failure(s)"); os.exit(1) end
