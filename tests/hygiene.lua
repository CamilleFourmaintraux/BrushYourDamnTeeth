-- The game's Lua (Kahlua) has no next(): make any use of it fail here too.
next = nil
-- Runs the built Only Vanilla Items mod's rules and server against a mock of the game API.
-- Run after `python3 build.py`:  luajit tests/hygiene.lua
local media = "dist/BrushYourDamnTeeth_OnlyVanillaItems/Contents/mods/BYDT_NoNewItems/42/media/lua/"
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
    if fields and fields.water then
        local fc = { amount = fields.water }
        function fc:isEmpty() return self.amount <= 0 end
        function fc:contains(f) return f == Fluid.Water end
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
local R, C, S = BYDT.Rules, BYDT.Config, BYDT.Server
local notes = {}
BYDT.Client = { receive = function(_, command, args)
    if command == "note" then table.insert(notes, args.key) end
end }
local function fire(name) for _, f in ipairs(events[name] or {}) do f() end end
local function seq(values) local i = 0; return function() i = i + 1; return values[i] or values[#values] end end

-- ------------------------------------------------------------ fairness rules
-- Risk is proportional to how far below the threshold hygiene is.
check(near(R.riskChance(0.15, 0.5, 0.0), 0.15), "full risk at hygiene 0")
check(near(R.riskChance(0.15, 0.5, 0.25), 0.075), "half risk halfway to the threshold")
check(R.riskChance(0.15, 0.5, 0.49) < 0.01, "almost no risk just below the threshold")
check(R.riskChance(0.15, 0.5, 0.5) == 0, "no risk at the threshold")

do -- grace period after a treatment, and the check timer restarts from the treatment
    local d = {}
    R.init(d, 0, 0, function() return 0 end)
    d.dentalHygiene = 0
    d.cavityStage, d.cavityStageTime = 1, 0
    R.clearCavity(d, 10)
    check(d.cavityGraceUntil == 10 + 72, "grace period starts at the treatment")
    check(d.lastDentalCheck == 10, "dental check timer reset by the treatment")
    check(not R.cavityRisk(d, 50, function() return 0 end), "no cavity during the grace period")
    check(R.cavityRisk(d, 83, function() return 0 end), "cavities possible again after the grace period")
    R.extractTooth(d, 100)
    check(d.teethPulled == 1 and d.cavityStage == 0 and d.cavityGraceUntil == 172, "extraction also gives a grace period")
end

do -- daily rating: two brushes on two days in a row raise hygiene, skipping days lowers it
    local d = {}
    R.init(d, 0, 0, function() return 0.5 end)
    d.dentalHygiene = 0.5
    for day = 1, 3 do
        R.brush(d, day * 24 - 20, 1.0); R.brush(d, day * 24 - 10, 1.0)
        R.rollover(d, day)
    end
    check(d.dentalHygiene > 0.5 and d.hygieneTrend == 1, "good days improve hygiene and set the trend")
    local before = d.dentalHygiene
    d.worstLevelToday = 3
    R.rollover(d, 4)
    check(d.dentalHygiene < before and d.hygieneTrend == -1, "a bad day lowers hygiene and the trend")
    local h = d.dentalHygiene
    R.rollover(d, 7) -- two skipped days are rated as days without brushing
    check(d.dentalHygiene < h, "skipped days lower hygiene")
end

do -- a brush is worth nothing right after the last one, a full brush 6 hours later
    local d = {}
    R.init(d, 0, 0, function() return 0.5 end)
    check(R.brushValue(d, 1) == 1, "the first brush is worth a full brush")
    check(R.brush(d, 1, 1) == 1 and R.brushesCounted(d) == 1, "and counts 100 points")
    check(R.brushValue(d, 1) == 0, "nothing right after")
    check(near(R.brushValue(d, 4), 0.5), "half a brush 3 hours later")
    R.brush(d, 4, 1)
    check(near(R.brushesCounted(d), 1.5), "half a brush counts 50 points")
    R.brush(d, 10, 1); R.brush(d, 16, 1)
    check(near(R.brushesCounted(d), 3) and R.brushValue(d, 30) == 0, "no more than 300 points a day")
    local f = {}
    check(R.floss(f, 0) == 1 and R.flossValue(f, 10) == 0.5 and R.flossValue(f, 20) == 1,
          "flossing recovers over 20 hours")
    local old = { rewardedBrushesToday = 2, lastRewardedBrushTime = 5, flossDay = 3, flossGainToday = 0.08 }
    R.migrate(old)
    check(old.brushPointsToday == 200 and old.lastBrushDoneTime == 5 and old.flossDay == nil
          and old.rewardedBrushesToday == nil, "old saves are converted")
end

do -- operation pain: a short burst without sustained pain still hurts until it ends
    local d = {}
    R.init(d, 0, 0, function() return 0.5 end)
    d.cavityStage = 1
    R.applyOp(d, "scrape", "success", 10)
    check(R.painTarget(d, 10.5) >= 15, "scrape burst pain lasts its hour")
    check(R.painTarget(d, 11.5) < 15, "scrape pain is gone after the burst")
end

do -- infection: without antibiotics a severe infection can't heal past the cap
    local d = {}
    R.init(d, 0, 0, function() return 0.5 end)
    R.setInfection(d, 3, 0)
    for _ = 1, 50 do R.infectionDay(d, true) end
    check(d.infectionHealing <= C.infection.capWithoutAntibiotics + 1e-9, "severe infection capped without antibiotics")
    check(R.antibiotics(d, 1) == "effective", "first dose is effective")
    check(R.antibiotics(d, 2) == "ineffective", "second dose too soon")
    check(R.antibiotics(d, 6) == "effective", "dose after cooldown")
    check(R.infectionProgress(d, 6, function() return 0.5 end) == "improved", "healing regresses the infection")
    check(d.infectionStage == 2, "severe -> moderate")
end

-- ------------------------------------------------------------ gameplay loop fixes
do -- an old Light save (no cavity, teeth or phantom fields) is filled in
    local old = { initialized = true, dentalHygiene = 0.6, rewardedBrushesToday = 1 }
    R.migrate(old)
    check(old.cavityStage == 0 and old.infectionStage == 0 and old.phantomStage == 0 and old.teethPulled == 0
          and old.brushPointsToday == 100, "old Light save migrated")
end

do -- eating dirties the teeth a little; brushing soon after works better
    local f = { dentalHygiene = 0.5 }
    check(near(R.ate(f, 10, 1, false), C.food.loss) and near(f.dentalHygiene, 0.5 - C.food.loss), "a meal costs a little hygiene")
    check(near(R.ate(f, 10, 1, true), C.food.loss * C.food.sugaryMult), "sugary food costs double")
    check(near(R.ate(f, 10, 0.5, false), C.food.loss * 0.5), "half an item costs half")
    for _ = 1, 20 do R.ate(f, 10, 1, true) end
    check(near(f.foodLossToday, C.food.dailyCap), "no more than the daily cap")
    local g = { lastBrushDoneTime = 0 }
    check(near(R.brushValue(g, 3), 0.5), "half a brush 3 hours later")
    R.ate(g, 2.5, 1, false)
    check(near(R.brushValue(g, 3), 0.75) and near(R.flossValue({ lastFlossTime = 0, lastMealTime = 2.5 }, 3), 0.225),
          "after a meal: half as much again")
    local h = { lastBrushDoneTime = 3 }
    R.ate(h, 3, 1, true)
    check(R.brushValue(h, 3) == 0, "brush, eat, brush again: still nothing")
    check(R.brushValue(g, 5) == 5 / 6, "the bonus fades after an hour")
    C.food.sugaryOnly = true
    check(R.ate({ dentalHygiene = 1 }, 0, 1, false) == 0, "sugary only: other food costs nothing")
    C.food.sugaryOnly = false
end

do -- sugary names: start of a part of the name, not anywhere in it
    local S = BYDT.Server
    for _, n in ipairs({ "CakeSlice", "ConeIcecream", "HardCandies", "FudgeePop", "Cupcake", "Chocolate_Candy" }) do
        check(S.isSugaryName(n), n .. " is sugary")
    end
    -- Modded food (Vanilla Foods Expanded names).
    for _, n in ipairs({ "RockyRoadIceCream", "VFXCheesecakeSlice", "CobblerPeach", "SwissRoll", "Painauchocolat" }) do
        check(S.isSugaryName(n), n .. " is sugary")
    end
    for _, n in ipairs({ "BlackCrappie", "PoppySeed", "Popcorn", "TinnedSoupOpen", "PotatoPancakes", "Apple",
                         "PlateChickenPotPie", "BagWingsHoneyBBQ", "SwissCheese", "TartarSauce" }) do
        check(not S.isSugaryName(n), n .. " is not sugary")
    end
    check(S.isSugaryFluid("VFX_RootBeer") and S.isSugaryFluid("Grenadine") and not S.isSugaryFluid("ColaDiet")
          and not S.isSugaryFluid("JuiceTomato") and not S.isSugaryFluid("VFX_Pilsner"), "sugary drinks")
end

do -- three brushes make a great day: more hygiene, faster infection healing
    local good = { dentalHygiene = 0.5, streakGameplay = 2, brushPointsToday = 200, bestEffToday = 1, lastRolloverDay = 1 }
    local great = { dentalHygiene = 0.5, streakGameplay = 2, brushPointsToday = 300, bestEffToday = 1, lastRolloverDay = 1 }
    R.rollover(good, 2); R.rollover(great, 2)
    check(near(great.dentalHygiene - 0.5, (good.dentalHygiene - 0.5) * C.greatDayMult), "a great day improves hygiene 1.5 times more")
    local a = { infectionStage = 2, infectionHealing = 0 }
    local b = { infectionStage = 2, infectionHealing = 0 }
    R.infectionDay(a, true); R.infectionDay(b, true, true)
    check(near(b.infectionHealing, a.infectionHealing * C.greatDayMult), "and heals an infection faster")
end

do -- a good day protects the streak for one day; the second missed day costs
    local t = { dentalHygiene = 0.5, streakGameplay = 2, lastDayGood = true, brushPointsToday = 0, lastRolloverDay = 1 }
    check(R.streakProtected(t), "a good day protects the next one")
    R.rollover(t, 2)
    check(t.streakGameplay == 2 and not R.streakProtected(t), "one missed day after a good day costs nothing")
    R.rollover(t, 3)
    check(t.streakGameplay == 1, "the second missed day in a row lowers the streak")
    t.brushPointsToday = 100
    R.rollover(t, 4)
    check(t.streakGameplay == 1, "one brush a day keeps the streak")
    t.lastDayGood, t.streakGameplay, t.brushPointsToday = true, 2, 0
    R.rollover(t, 7) -- three days offline
    check(t.streakGameplay == 0, "only one day is protected, even offline")
end

do -- the dental day starts at 4:00, not at the game's 7:00
    check(R.dayIndex(3, 3.9) == 3 and R.dayIndex(3, 4) == 4 and R.dayIndex(3, 6.9) == 4, "day turns at 4:00")
    check(R.dayIndex(4, 7) == 4 and R.dayIndex(4, 23) == 4, "and stays the same once the game counts the night")
end

do -- only brushes a few hours apart make a good day
    local d = {}
    R.init(d, 0, 0, function() return 0.5 end)
    d.dentalHygiene = 0.4
    for day = 1, 6 do
        local t = (day - 1) * 24 + 8
        R.brush(d, t, 1)
        R.brush(d, t + 1, 1)
        R.rollover(d, day)
    end
    check(near(d.dentalHygiene, 0.4), "two brushes back to back are not a good day")
    for day = 7, 9 do
        local t = (day - 1) * 24 + 8
        R.brush(d, t, 1)
        R.brush(d, t + 12, 1)
        R.rollover(d, day)
    end
    check(d.dentalHygiene > 0.4, "morning and evening brushes are good days")
end

do -- a moderate infection clears with four good days, within one cycle
    local d = {}
    R.init(d, 0, 0, function() return 0.5 end)
    R.setInfection(d, 2, 0)
    for _ = 1, 4 do R.infectionDay(d, true) end
    check(R.infectionProgress(d, 90, function() return 0.99 end) == "improved" and d.infectionStage == 1,
          "brushing well clears a moderate infection")
end

do -- no new cavity or infection the day after a good day
    local d = {}
    R.init(d, 0, 0, function() return 0.5 end)
    d.dentalHygiene = 0
    local zero = function() return 0 end
    d.brushPointsToday = 200
    R.rollover(d, 1)
    check(not R.cavityRisk(d, 30, zero), "no cavity while brushing well")
    check(not R.infectionRisk(d, 30, zero), "no infection while brushing well")
    R.rollover(d, 2) -- a day without brushing
    check(R.cavityRisk(d, 54, zero), "neglect brings cavities back")
    check(R.infectionRisk(d, 54, zero), "neglect brings infections back")
end

do -- phantom pain fades after the last extraction
    local d = {}
    R.init(d, 0, 0, function() return 0.5 end)
    d.teethPulled = 1
    local zero = function() return 0 end
    check(not R.phantomRisk(d, 10, zero), "teeth lost before tracking don't cause phantom pain")
    R.extractTooth(d, 100)
    check(R.phantomRisk(d, 101, zero), "phantom pain right after an extraction")
    R.setPhantom(d, 0, 101)
    check(R.phantomFade(d, 100 + 7 * 24) > 0.4 and R.phantomFade(d, 100 + 7 * 24) < 0.6, "half as likely after a week")
    check(not R.phantomRisk(d, 100 + 15 * 24, zero), "gone after two weeks")
    C.phantom.fadeDays = 0
    check(R.phantomRisk(d, 100 + 30 * 24, zero), "fade can be turned off")
    C.phantom.fadeDays = 14
end

do -- operation odds shown to the player match the roll
    check(R.opSuccessChance("extract", 0) < 0.3 and R.opSuccessChance("extract", 1) > 0.9, "extraction odds")
    check(R.opSuccessChance("scrape", 1) < 0.3 and R.opSuccessChance("scrape", 2) > 0.9, "scrape odds")
    for _, op in ipairs({ "scrape", "extract" }) do
        for fa = 0, 4 do
            local ok, n = 0, 400
            for i = 1, n do
                local r = (i - 0.5) / n
                if R.opResult(op, fa, function() return r end) >= 0.5 then ok = ok + 1 end
            end
            check(math.abs(ok / n - R.opSuccessChance(op, fa)) < 0.01, op .. " odds at First Aid " .. fa)
        end
    end
end

do -- check teeth advice
    local d = {}
    R.init(d, 0, 0, function() return 0.5 end)
    d.dentalHygiene = 0.9
    check(R.checkAdvice(d) == nil, "no advice when all is well")
    d.dentalHygiene = 0.4
    check(R.checkAdvice(d) == "routine", "advice to brush morning and evening")
    d.brushPointsToday = 200
    check(R.checkAdvice(d) == "keepUp", "encouraged on the first good day")
    d.streakGameplay = 1
    check(R.checkAdvice(d) == "onTrack", "on track once good days add up")
    d.cavityStage = 1
    check(R.checkAdvice(d) == "cavityScrape", "an early cavity can be scraped")
    d.cavityStage = 3
    check(R.checkAdvice(d) == "cavityExtract", "a late cavity must be pulled")
end

-- ------------------------------------------------------------ server, single player
local p = newPlayer()
onlinePlayers = { p }
S.hello(p)
local d = S.data(p)
check(d.initialized and d.dentalHygiene >= 0.6, "character initialised with a starting hygiene")

local paste = newPlayer_give(p, "Toothpaste", { uses = 0.015 })
local brush = newPlayer_give(p, "Toothbrush", { cond = 2 })
notes = {}
S.brush(p, { paste = paste.id, brush = brush.id })
check(near(paste.uses, 0.005), "a brush uses 1/100 of the tube")
check(brush.cond == 1, "a brush wears the toothbrush by ConditionMax/60")
check(d.brushPointsToday == 100 and #notes == 0, "a first full brush counts silently")
hours = hours + 5
S.brush(p, { paste = paste.id, brush = brush.id })
check(p.inv:getItemWithIDRecursiv(paste.id) == nil, "an empty tube is removed")
check(p.inv:getItemWithIDRecursiv(brush.id) == nil, "a worn-out toothbrush is removed")

local paste2 = newPlayer_give(p, "Toothpaste")
S.brush(p, { paste = paste2.id })
check(notes[#notes] == "UI_BYDT_NoEffect_Recent", "brushing again too soon says it did nothing")

local floss = newPlayer_give(p, "DentalFloss")
notes = {}
S.floss(p, { floss = floss.id })
check(notes[1] == "UI_BYDT_Floss_Done" and near(floss.uses - floss.md.BYDT_owed / floss.doses, 1 - 1 / 15), "floss helps once and uses 1/15")
S.floss(p, { floss = floss.id })
check(notes[2] == "UI_BYDT_NoEffect_Recent", "flossing again right away does nothing")

-- Operations are decided by the server, with its own checks.
d.cavityStage, d.cavityStageTime = 2, hours
local pliers = newPlayer_give(p, "Pliers")
notes = {}
S.op(p, { op = "scrape", tool = pliers.id })
check(notes[1] == "Tooltip_BYDT_Op_WrongStage", "no scraping a stage 2 cavity")
S.op(p, { op = "extract", tool = pliers.id })
check(notes[2] == "Tooltip_BYDT_Op_NeedDisinfectant", "extraction needs a disinfectant by default")
local wipes = newPlayer_give(p, "AlcoholWipes")
randValue = 0.99
S.op(p, { op = "extract", tool = pliers.id, disinfection = wipes.id })
check(d.teethPulled == 1 and d.cavityStage == 0, "extraction with first aid 0 can succeed (recommended level 2)")
check(d.cavityGraceUntil == hours + 72, "extraction starts the grace period")
check(p.pain >= 90, "extraction hurts")

local rag = newPlayer_give(p, "AlcoholRippedSheets")
d.cavityStage = 1
p.firstAid = 0
notes = {}
S.op(p, { op = "scrape", tool = pliers.id, disinfection = rag.id })
check(notes[1] == "Tooltip_BYDT_Op_NeedFirstAid", "scraping needs First Aid 1")

-- Ticks: an untreated cavity hurts every minute, unhappiness builds every 10 minutes.
p.pain = 0
d.opPainBurstUntil, d.opPainSustainedUntil = nil, nil
fire("EveryOneMinute")
check(p.pain == 12, "an early cavity hurts")
-- Long-term hygiene has no direct effect: only the visible mouth-state moodle does.
d.dentalHygiene = 0.05
local before = p.unhappy
fire("EveryTenMinutes")
check(p.unhappy == before, "low hygiene alone has no direct effect")
check(R.painTarget(d, hours) == 12, "low hygiene alone adds no pain")
C.hygieneUnhappyMult = 1
fire("EveryTenMinutes")
check(p.unhappy > before, "servers can turn the hygiene unhappiness back on")
C.hygieneUnhappyMult = 0
before = p.unhappy
d.lastBrushTime = hours - 4 * 24
fire("EveryTenMinutes")
check(p.unhappy > before, "a filthy mouth makes the character unhappy")
d.lastBrushTime = hours

-- Daily rollover tells the player when hygiene changes.
notes = {}
d.worstLevelToday = 4
nights = nights + 1
fire("EveryHours")
check(notes[1] == "UI_BYDT_Rollover_worse", "the player hears that their teeth got worse")

-- Time away from the server doesn't count.
d.lastSeen = hours
local brushedAt = d.lastBrushTime
hours = hours + 48
S.hello(p)
check(near(d.lastBrushTime, brushedAt + 48), "offline time is not counted")

-- ------------------------------------------------------------ server, multiplayer
mp = true
sent, synced = {}, {}
local paste3 = newPlayer_give(p, "Toothpaste")
hours = hours + 10
S.brush(p, { paste = paste3.id })
check(paste3.synced, "item changes are synced to clients")
local gotState = false
for _, s in ipairs(sent) do if s[1] == "state" then gotState = true end end
check(gotState, "the new state is sent to the client")
p.pain = 0
fire("EveryOneMinute")
local bodySynced = false
for _, m in ipairs(synced) do if m == "body" then bodySynced = true end end
check(bodySynced, "head pain is synced")
p.unhappy = 0
d.lastBrushTime = hours - 4 * 24
fire("EveryTenMinutes")
local stat = nil
for _, m in ipairs(synced) do if type(m) == "number" then stat = m end end
check(stat == 2, "unhappiness synced with its own stat bit")

-- Brushing with a toothbrush but no toothpaste still counts, less well.
do
    local tb = newPlayer_give(p, "Toothbrush")
    hours = hours + 10
    local before = d.brushPointsToday or 0
    S.brush(p, { brush = tb.id })
    check((d.brushPointsToday or 0) > before and near(d.lastBrushEffectiveness, 0.7),
          "brushing without toothpaste works at reduced effectiveness")
    check(tb.cond < 60, "the toothbrush still wears")
end

-- Check teeth explains the mood cost and gives advice.
do
    sent = {}
    d.dentalHygiene, d.cavityStage, d.brushPointsToday, d.hygieneTrend = 0.25, 0, 0, -1
    S.check(p)
    local keys = {}
    for _, m in ipairs(sent) do
        if m[1] == "check" then for _, l in ipairs(m[2].lines) do keys[l.key] = true end end
    end
    check(keys["UI_BYDT_Advice_routine"], "check teeth gives the brushing advice")
end

-- Toothless from half the teeth lost (sandbox), only all of them at 100 %.
do
    check(not R.toothless({ teethPulled = 15 }) and R.toothless({ teethPulled = 16 }) and not R.toothless({}),
          "toothless from half the teeth lost")
    local saved = C.toothlessPercent
    C.toothlessPercent = 100
    check(not R.toothless({ teethPulled = 31 }) and R.toothless({ teethPulled = 32 }), "100 %: only all teeth")
    C.toothlessPercent = saved
end

-- With no teeth left, every line speaks of the mouth, and says all the teeth are gone.
do
    sent = {}
    local lost = d.teethPulled
    d.teethPulled, d.hygieneTrend = C.totalTeeth, -1
    S.check(p)
    local said = {}
    for _, m in ipairs(sent) do
        if m[1] == "check" then for _, l in ipairs(m[2].lines) do said[#said + 1] = l.key end end
    end
    local all = table.concat(said, " ")
    check(all:find("UI_BYDT_CheckMouth_") and all:find("UI_BYDT_Trend_worseMouth") and all:find("UI_BYDT_MissingTeeth_all")
          and not all:find("UI_BYDT_Trend_worse ") and not all:find("CheckTeeth_"), "toothless check: " .. all)
    d.teethPulled = lost
end

-- Homemade toothpaste needs water, and is used up.
do
    local charcoal = newPlayer_give(p, "Charcoal")
    hours = hours + 10
    sent = {}
    local before = d.lastBrushTime
    S.brush(p, { paste = charcoal.id })
    local noted = false
    for _, m in ipairs(sent) do if m[1] == "note" and m[2].key == "UI_BYDT_NeedWater" then noted = true end end
    check(noted and d.lastBrushTime == before and charcoal.md.BYDT_uses == nil,
          "no brushing with charcoal without water, nothing used")
    local bottle = newPlayer_give(p, "WaterBottle", { water = 1 })
    S.brush(p, { paste = charcoal.id })
    check(d.lastBrushTime == hours and charcoal.md.BYDT_uses == 1 and near(bottle.fc.amount, 0.95),
          "charcoal brushing uses water and one use of the charcoal")
    check(near(d.lastBrushEffectiveness, R.effectiveness(C.efficiency.finger, 0.6, true)), "charcoal is a weaker paste")
    check(near(charcoal.weight, 0.72), "the charcoal gets lighter as it is used")
    for i = 1, 9 do hours = hours + 5; S.brush(p, { paste = charcoal.id }) end
    check(p.inv:getItemWithIDRecursiv(charcoal.id) == nil, "a piece of charcoal lasts 10 brushes")
    for i = #p.items, 1, -1 do if p.items[i] == bottle then table.remove(p.items, i) end end
    d.brushPointsToday = 0 -- leave the day as the next checks expect it
end

-- The game keeps whole doses: a floss with 5 doses still lasts FlossUses flosses.
do
    local floss = item("DentalFloss", { doses = 5 })
    local gone = false
    for i = 1, C.flossUses do gone = S.useDrainable(floss, C.flossUses) end
    check(gone, "a 5-dose floss lasts exactly FlossUses flosses")
    floss = item("DentalFloss", { doses = 5 })
    for i = 1, 3 do S.useDrainable(floss, 15) end
    check(floss:getCurrentUses() == 4, "a dose goes every 3 flosses")
    local soda = item("BakingSoda", { doses = 10 })
    S.useDrainable(soda, C.homemadeUses(C.homemade.BakingSoda))
    check(soda:getCurrentUses() == 9, "each brush takes a visible dose of baking soda")
end

-- A boiled bandage disinfects and comes back dirty.
do
    check(S.isDisinfection(item("AlcoholBandage"), "any"), "a sterilised bandage disinfects")
end

-- Admin-only debug commands.
p.getRole = function() return { hasCapability = function() return false end } end
Capability = { AddItem = "AddItem" }
local h = d.dentalHygiene
S.debug(p, { what = "hygiene", value = 1 })
check(d.dentalHygiene == h, "players without rights can't use debug commands")

-- Admins change the clicked player, not themselves.
do
    local other = newPlayer()
    other.md = {}
    S.hello(other)
    local od = S.data(other)
    p.getRole = function() return { hasCapability = function() return true end } end
    getPlayerByOnlineID = function(id) return id == 7 and other or nil end
    local mine = d.dentalHygiene
    S.debug(p, { what = "hygiene", value = 0.3, targetId = 7 })
    check(near(od.dentalHygiene, 0.3) and d.dentalHygiene == mine, "debug applies to the clicked player")
    S.debug(p, { what = "hygiene", value = 0.3, targetId = 99 })
    check(d.dentalHygiene == mine, "debug on a player who left does nothing")

    -- Fast lethal infection: the clicked player dies within minutes of game time.
    local parts = {}
    for i = 1, 3 do
        local part = { hp = 100 }
        function part:getHealth() return self.hp end
        function part:SetHealth(v) self.hp = v end
        parts[i] = part
    end
    local body = other.getBodyDamage(other)
    body.getBodyParts = function() return list(parts) end
    other.getBodyDamage = function() return body end
    S.debug(p, { what = "lethalFast", value = 0, targetId = 7 })
    check(od.infectionStage == 4 and od.debugFastDrain, "fast lethal infection set")
    local saved = onlinePlayers
    onlinePlayers = { other }
    local ticks = 0
    while not other.killed and ticks < 200 do ticks = ticks + 1; fire("EveryTenMinutes") end
    onlinePlayers = saved
    check(other.killed and ticks <= 60, "a fast lethal infection kills within ten game hours (" .. ticks .. " ticks)")
    -- Clicking it again stops it.
    S.debug(p, { what = "lethalFast", value = 0 })
    S.debug(p, { what = "lethalFast", value = 0 })
    check((d.infectionStage or 0) == 0 and not d.debugFastDrain, "fast lethal infection is a toggle")
    p.getRole = function() return { hasCapability = function() return false end } end
end

-- The recommended First Aid level is the lowest one reaching 90 % success.
do
    check(R.recommendedFirstAid("scrape", 0) == 2 and R.opSuccessChance("scrape", 2) >= 0.9
          and R.opSuccessChance("scrape", 1) < 0.9, "scrape: level 2 reaches 90 % on yourself")
    check(R.recommendedFirstAid("extract", 0) == 1, "extract: level 1 reaches 90 % on yourself")
    check(R.recommendedFirstAid("scrape", 0.75) == 1, "a big bonus lowers the recommendation")
    local saved = C.ops.successMult
    C.ops.successMult = 0.6
    check(R.recommendedFirstAid("scrape", 0) == C.ops.firstAidRec.scrape, "90 % out of reach: the level with the best chance")
    C.ops.successMult = saved
end

-- How players are named to each other.
do
    local john = { getUsername = function() return "cam3_ha" end,
                   getDescriptor = function() return { getForename = function() return "John" end,
                                                       getSurname = function() return "Smith" end } end }
    local expected = { username = "cam3_ha", first = "John", last = "Smith", full = "John Smith",
                       first_user = "John [cam3_ha]", last_user = "Smith [cam3_ha]", full_user = "John Smith [cam3_ha]" }
    for style, name in pairs(expected) do
        check(C.playerName(john, style) == name, "name style " .. style .. " gives " .. name)
    end
    local nameless = { getUsername = function() return "cam3_ha" end,
                       getDescriptor = function() return { getForename = function() return "" end,
                                                           getSurname = function() return "" end } end }
    check(C.playerName(nameless, "full_user") == "cam3_ha", "no character name: the username")
    check(C.nameStyle == "username", "username by default")
end

-- Operating on another player: ask, consent, then the surgeon's skill on the patient's mouth.
do
    check(near(R.opSuccessChance("extract", 0, 0.5) - R.opSuccessChance("extract", 0), 0.5)
          or R.opSuccessChance("extract", 0, 0.5) == 1, "the bonus adds 50 points of success chance")
    local clock = 0
    getTimestampMs = function() return clock end
    local function placed(pl, id, name, x)
        pl.getOnlineID = function() return id end
        pl.getDisplayName = function() return name end
        pl.getX = function() return x end
        pl.getY = function() return 0 end
        pl.getZ = function() return 0 end
        return pl
    end
    local surgeon = placed(newPlayer(), 20, "Doc", 0)
    local patient = placed(newPlayer(), 21, "Bob", 1)
    S.hello(surgeon); S.hello(patient)
    local pd = S.data(patient)
    getPlayerByOnlineID = function(id) return (id == 20 and surgeon) or (id == 21 and patient) or nil end
    local function lastTo(pl, command)
        for i = #sent, 1, -1 do if sent[i].to == pl and sent[i][1] == command then return sent[i][2] end end
    end
    local saved = sendServerCommand
    sendServerCommand = function(pl, _, command, args) table.insert(sent, { command, args, to = pl }) end
    pd.cavityStage, pd.cavityStageTime = 0, hours
    S.opAsk(surgeon, { op = "extract", targetId = 21 })
    check(lastTo(surgeon, "note").key == "UI_BYDT_OpAsk_notNeeded" and not lastTo(patient, "opAsk"), "no asking for a healthy tooth")
    pd.cavityStage = 3
    S.opAsk(surgeon, { op = "extract", targetId = 21 })
    check(lastTo(patient, "opAsk").from == "Doc", "the patient is asked")
    onlinePlayers = { surgeon, patient }
    S.pushState(patient)
    check(lastTo(surgeon, "cavity").stage == 3 and lastTo(surgeon, "cavity").id == 21, "others learn the patient's cavity stage")
    local count = #sent
    S.pushState(patient)
    check(#sent == count + 1, "only when it changes")
    S.hello(surgeon)
    check(lastTo(surgeon, "cavities").list[1].stage == 3, "a player who joins learns everyone's stage")
    count = #sent
    S.resyncCavities()
    check(#sent == count + 2 and lastTo(surgeon, "cavities").list[1].id == 21, "the hourly resync reaches everyone")
    pd.cavityStage = 0
    S.resyncCavities()
    check(#lastTo(surgeon, "cavities").list == 0, "an empty list clears what clients knew")
    count = #sent
    S.resyncCavities()
    check(#sent == count, "nothing is sent while nobody has a cavity")
    pd.cavityStage = 3
    onlinePlayers = {}
    S.opAnswer(patient, { accept = false })
    check(lastTo(surgeon, "note").key == "UI_BYDT_OpAsk_declined" and not lastTo(surgeon, "opConsent"), "a no stops it")
    local pliers2 = newPlayer_give(surgeon, "Pliers")
    local wipes2 = newPlayer_give(surgeon, "AlcoholWipes")
    S.op(surgeon, { op = "extract", tool = pliers2.id, disinfection = wipes2.id, targetId = 21 })
    check(lastTo(surgeon, "note").key == "UI_BYDT_OpAsk_noConsent" and pd.cavityStage == 3, "no operating without consent")
    S.opAsk(surgeon, { op = "extract", targetId = 21 })
    clock = 61000
    S.opAnswer(patient, { accept = true })
    check(not lastTo(surgeon, "opConsent"), "a late answer is ignored")
    S.opAsk(surgeon, { op = "extract", targetId = 21 })
    S.opAnswer(patient, { accept = true })
    check(lastTo(surgeon, "opConsent").targetId == 21, "a yes lets the surgeon operate")
    surgeon.firstAid, patient.firstAid = 5, 0
    randValue = 0.99
    local surgeonPain, teeth = surgeon.pain, pd.teethPulled or 0
    S.op(surgeon, { op = "extract", tool = pliers2.id, disinfection = wipes2.id, targetId = 21 })
    check(pd.teethPulled == teeth + 1 and pd.cavityStage == 0, "the patient's tooth is pulled")
    check(patient.pain >= 45 and surgeon.pain == surgeonPain, "the patient feels it, not the surgeon")
    check(lastTo(patient, "note").key:find("UI_BYDT_Patient_extract_") and lastTo(surgeon, "note").key:find("UI_BYDT_Surgeon_extract_"),
          "both are told, each from their side")
    local wipesLeft = surgeon.inv:getItemWithIDRecursiv(wipes2.id)
    check(wipesLeft == nil or wipesLeft.uses < 1, "the surgeon's disinfection is used")
    pd.cavityStage = 3
    S.op(surgeon, { op = "extract", tool = pliers2.id, targetId = 21 })
    check(lastTo(surgeon, "note").key == "UI_BYDT_OpAsk_noConsent", "a consent is used once")
    -- Walking away before answering: the request lapses without a word to the surgeon.
    S.opAsk(surgeon, { op = "extract", targetId = 21 })
    patient.getX = function() return 9 end
    local before = #sent
    S.opAnswer(patient, { accept = false })
    check(#sent == before, "a far-away refusal says nothing")
    patient.getX = function() return 1 end
    S.opAsk(surgeon, { op = "extract", targetId = 21 })
    patient.getX = function() return 9 end
    S.opAnswer(patient, { accept = true })
    check(#sent == before + 2, "a far-away yes doesn't send the surgeon off")
    patient.getX = function() return 1 end
    S.opAsk(surgeon, { op = "extract", targetId = 21 }); S.opAnswer(patient, { accept = true })
    patient.getX = function() return 9 end
    S.op(surgeon, { op = "extract", tool = pliers2.id, targetId = 21 })
    check(lastTo(surgeon, "note").key == "UI_BYDT_OpAsk_tooFar" and pd.cavityStage == 3, "the patient must stay close")
    sendServerCommand = saved
end

-- ------------------------------------------------------------ client warnings
mp = false
package.path = "dist/BrushYourDamnTeeth_OnlyVanillaItems/Contents/mods/BYDT_NoNewItems/42/media/lua/client/?.lua;" .. package.path
getText = function(k) return k end
getSpecificPlayer = function() return p end
sendClientCommand = noop
require "BYDT_Client"
local said = {}
p.getPlayerNum = function() return 0 end
p.setHaloNote = function(_, text) table.insert(said, text) end
BYDT.Client.receive = BYDT.Client.receive -- real client handlers from here on
S.pushState(p) -- single player: the server hands the state straight to the client

-- The patient answers a yes/no window; the answer goes to the server.
do
    local shown, answers = nil, {}
    ISModalDialog = { new = function(_, x, y, w, h, text, yesno, target, onclick, num)
        shown = { text = text, click = function(yes) onclick(target, { internal = yes and "YES" or "NO" }) end,
                  initialise = noop, addToUIManager = noop }
        return shown
    end }
    local savedReceive = S.receive
    S.receive = function(_, command, args) table.insert(answers, { command, args }) end
    BYDT.Client.receive(p, "opAsk", { op = "extract", from = "Doc" })
    check(shown and shown.text == "UI_BYDT_OpAsk_extract", "the patient sees who asks for what")
    shown.click(true)
    check(answers[1][1] == "opAnswer" and answers[1][2].accept == true, "yes is sent back")
    -- The window closes by itself when the patient walks away from the surgeon.
    local doc = { getX = function() return 0 end, getY = function() return 0 end, getZ = function() return 0 end,
                  isDead = function() return false end }
    getSpecificPlayer = function(n) return n == 1 and doc or p end
    p.getX, p.getY, p.getZ = function() return 1 end, function() return 0 end, function() return 0 end
    BYDT.Client.receive(p, "opAsk", { op = "scrape", from = "Doc", targetNum = 1 })
    local closed = false
    shown.destroy = function() closed = true end
    for _ = 1, 30 do shown:update() end
    check(not closed, "stays open while they are close")
    p.getX = function() return 9 end
    for _ = 1, 30 do shown:update() end
    check(closed, "closes when the patient walks away")
    getSpecificPlayer = function() return p end
    S.receive = savedReceive
end
local function start(event, ...) said = {}; BYDT.fire(event, p, ...); return said[1] end

hours = hours + 10
BYDT.Client.states[0] = nil; S.pushState(p)
local function tooltip(event)
    local option = { toolTip = { description = "" } }
    BYDT.fire(event, p, option, "label")
    return option.toolTip.description
end
check(tooltip("brushOption"):find("Tooltip_BYDT_Efficiency", 1, true)
      and not tooltip("brushOption"):find("Tooltip_BYDT_FullIn", 1, true), "full efficiency shown, nothing to wait for")
local paste4 = newPlayer_give(p, "Toothpaste")
S.brush(p, { paste = paste4.id })
check(tooltip("brushOption"):find("Tooltip_BYDT_FullIn", 1, true), "right after brushing: how long until full")
check(start("brushStart") == nil, "nothing said when brushing starts")
S.floss(p, { floss = floss.id })
check(tooltip("flossOption"):find("Tooltip_BYDT_FullIn", 1, true), "same for flossing")

-- Check Teeth: the server is asked when the check starts, and the action says the lines.
do
    local spoken
    local action = { speak = function(_, messages) spoken = messages; return true end }
    local asked
    BYDT.Client.send = function(_, command) asked = command end
    BYDT.fire("checkStart", p, action)
    check(asked == "check", "the server is asked as the check starts")
    check(BYDT.Core.CHECK_TEETH_SPEAKS, "the character speaks while checking")
    said = {}
    BYDT.Client.receive(p, "check", { lines = { { key = "A" }, { key = "B" }, { key = "C" } } })
    check(spoken and #spoken == 3 and spoken[3] == "C" and #said == 0, "the action says every line")

    -- The action already ended: the lines follow one another above the head.
    local halo = 0
    p.getHaloTimerCount = function() return halo end
    p.isDead = function() return false end
    getTimestampMs = function() return 0 end
    action.speak = function() return false end
    BYDT.fire("checkStart", p, action)
    said = {}
    BYDT.Client.receive(p, "check", { lines = { { key = "A" }, { key = "B" } } })
    check(#said == 1 and said[1] == "A", "first line shown alone")
    halo = 100; fire("OnTick")
    check(#said == 1, "the next line waits for the first to fade")
    halo = 0; fire("OnTick")
    check(said[2] == "B", "then the next line")
    fire("OnTick")
    check(#said == 2, "nothing more to show")
end

d.infectionStage, d.infectionLastAntibiotics = 2, hours - 1
S.pushState(p)
do
    local option = { toolTip = { description = "" } }
    local context = { getOptionFromName = function(_, name) return name == "Take" and option or nil end }
    local pill = item("Antibiotics")
    pill.getCustomMenuOption = function() return "Take" end
    getText = function(k) return k end
    for _, f in ipairs(events.OnFillInventoryObjectContextMenu) do f(0, context, { { items = { pill } } }) end
    check(option.toolTip.description:find("Tooltip_BYDT_AntibioticsTooSoon", 1, true),
          "the antibiotics tooltip says a dose is too soon")
    d.infectionLastAntibiotics = hours - 10
    S.pushState(p)
    option.toolTip.description = ""
    for _, f in ipairs(events.OnFillInventoryObjectContextMenu) do f(0, context, { { items = { pill } } }) end
    check(option.toolTip.description:find("Tooltip_BYDT_AntibioticsHelp", 1, true), "and when it will help")
end

if failures == 0 then print("hygiene: all checks passed") else os.exit(1) end
