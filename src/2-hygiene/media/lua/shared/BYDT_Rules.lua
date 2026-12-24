-- Dental rules on a character's data table, without touching the game: the server
-- (or single player) calls them and applies the results. Times are world-age hours,
-- days are nights survived, rand() returns a number in [0, 1).
require "BYDT_Config"

BYDT = BYDT or {}
BYDT.Rules = BYDT.Rules or {}
local R = BYDT.Rules
local C = BYDT.Config

local function clamp01(x)
    if x < 0 then return 0 elseif x > 1 then return 1 end
    return x
end

-- Time fields, shifted together when a character is away (see R.pause). Upper
-- layers add their own.
R.TIME_FIELDS = R.TIME_FIELDS or {
    "lastBrushTime", "lastBrushDoneTime", "lastFlossTime", "lastMealTime", "lastChewTime", "cavityStageTime", "lastDentalCheck",
    "deadToothInfectTime", "cavityGraceUntil", "infectionStageTime", "lastInfectionCheck",
    "infectionLastAntibiotics", "phantomPhaseTime", "lastPhantomCheck",
    "opPainBurstUntil", "opPainSustainedUntil", "lastSeen", "lastExtractionTime",
}

-- ================================================================ setup
function R.startingHygiene(rand)
    local mode, T = C.startingHygiene, C.hygieneTiers
    local function between(lo, hi) return lo + (hi - lo) * rand() end
    if mode == "random" then return rand() end
    if mode == "random_pristine_fair" then return between(T.fair, T.pristine) end
    if mode == "random_healthy_bad" then return between(T.bad, T.healthy) end
    if mode == "random_poor_rotting" then return between(T.rotting, T.poor) end
    return T[mode] or 1.0
end

function R.init(d, now, day, rand)
    if d.initialized then return false end
    d.lastBrushTime = now
    d.lastRolloverDay = day
    d.brushesToday, d.brushPointsToday = 0, 0
    d.worstLevelToday, d.bestEffToday = 0, 0
    d.dentalHygiene = R.startingHygiene(rand)
    d.streakGameplay, d.streakDisplay = 0, 0
    d.teethPulled = C.startingTeethLost
    d.cavityStage, d.infectionStage, d.phantomStage = 0, 0, 0
    d.infectionHealing = 0
    d.lastSeen = now
    d.initialized = true
    return true
end

-- A character away from the world (disconnected) doesn't age: everything waits.
function R.pause(d, hours)
    if hours <= 0 then return end
    for _, key in ipairs(R.TIME_FIELDS) do
        if type(d[key]) == "number" then d[key] = d[key] + hours end
    end
    if type(d.lastRolloverDay) == "number" then
        d.lastRolloverDay = d.lastRolloverDay + math.floor(hours / 24 + 0.5)
    end
end

-- ============================================================ dental day
-- The game counts a new night at 7:00, so a 6:30 brush would count for the day
-- before. The dental day starts at C.dayStartHour (4:00) instead: an evening brush
-- and an early-morning one fall on the right days. Same numbering as nights survived.
function R.dayIndex(nightsSurvived, timeOfDay)
    if timeOfDay >= C.dayStartHour and timeOfDay < 7 then return nightsSurvived + 1 end
    return nightsSurvived
end

function R.today(gameTime)
    return R.dayIndex(gameTime:getNightsSurvived(), gameTime:getTimeOfDay())
end

-- ========================================================== mouth state
function R.daysSinceBrush(d, now)
    return math.max(0, now - (d.lastBrushTime or now)) / 24
end

-- Mouth-state moodle level: 0 (clean) to 4.
function R.mouthLevel(d, now)
    if not C.mouthStateEnabled then return 0 end
    local days, level = R.daysSinceBrush(d, now), 0
    for i, threshold in ipairs(C.mouthDays) do
        if days >= threshold then level = i end
    end
    return level
end

function R.noteMouthLevel(d, level)
    if level > (d.worstLevelToday or 0) then d.worstLevelToday = level end
end

-- =============================================================== brushing
function R.effectiveness(brushEff, pasteEff, hasWater)
    local e = brushEff * C.brushWeight + pasteEff * C.pasteWeight
    if hasWater then e = e + C.waterBonus end
    if e < C.effMin then return C.effMin elseif e > C.effMax then return C.effMax end
    return e
end

-- Saves from the old Brush Your Damn Teeth (1.x): its lethal drain kept the health
-- each body part may not exceed in `floors` (and the health to give back in `base`);
-- here it is `ceilings`, and nothing is given back.
local function migrateDrain(d)
    local drain = d.infectionDrain
    if type(drain) ~= "table" then
        d.infectionDrain = nil
    elseif type(drain.ceilings) ~= "table" then
        local ceilings = {}
        for key, value in pairs(type(drain.floors) == "table" and drain.floors or {}) do
            if type(value) == "number" then ceilings[tostring(key)] = value end
        end
        d.infectionDrain = { phase = tonumber(drain.phase) or 1, ceilings = ceilings }
    end
    -- 1.7.x kept only the head, in its own fields.
    if type(d.infectionHeadFloor) == "number" and (d.infectionStage or 0) >= 4 and BodyPartType then
        d.infectionDrain = d.infectionDrain or { phase = 1, ceilings = {} }
        local head = tostring(BodyPartType.ToIndex(BodyPartType.Head))
        d.infectionDrain.ceilings[head] = d.infectionDrain.ceilings[head] or d.infectionHeadFloor
    end
    d.infectionHeadFloor, d.infectionHeadBaseline = nil, nil
end

-- Saves from before brush points: one counted brush was worth a full brush.
function R.migrate(d)
    if d.rewardedBrushesToday ~= nil then
        d.brushPointsToday = d.brushPointsToday or d.rewardedBrushesToday * 100
        d.rewardedBrushesToday = nil
    end
    if d.lastRewardedBrushTime ~= nil then
        d.lastBrushDoneTime = d.lastBrushDoneTime or d.lastRewardedBrushTime
        d.lastRewardedBrushTime = nil
    end
    d.flossDay, d.flossGainToday = nil, nil
    -- Old fields nothing reads any more (hands are no longer kept in the save).
    d.lastBrushDay, d._savedPrimary, d._savedSecondary, d._savedTwoHanded = nil, nil, nil, nil
    d.infectionGoodDays = nil
    migrateDrain(d)
    -- Old Light saves had no cavities, teeth or phantom pain.
    d.cavityStage = d.cavityStage or 0
    d.infectionStage = d.infectionStage or 0
    d.phantomStage = d.phantomStage or 0
    d.teethPulled = d.teethPulled or 0
    d.brushPointsToday = d.brushPointsToday or 0
end

-- How much an action is worth now, 0 to 1: nothing right after doing it, then back
-- to full over `hours`, in a straight line.
local function recovered(last, now, hours)
    if not last or hours <= 0 then return 1 end
    return clamp01((now - last) / hours)
end
R.recovered = recovered

-- Brushing or flossing soon after eating works better (C.food.bonusMult).
function R.mealBonus(d, now)
    local last = d.lastMealTime
    if not last or C.food.bonusHours <= 0 or now < last or now - last > C.food.bonusHours then return 1 end
    return C.food.bonusMult
end

-- Eating or drinking (not water): `portion` 0 to 1 of the item. Returns the hygiene lost.
-- `chewed`: food that needs chewing (BYDT_Food.lua), remembered for toothpicks.
function R.ate(d, now, portion, sugary, chewed)
    d.lastMealTime = now
    if chewed then d.lastChewTime = now end
    if C.food.sugaryOnly and not sugary then return 0 end
    local loss = C.food.loss * clamp01(portion or 1) * (sugary and C.food.sugaryMult or 1)
    if C.food.dailyCap > 0 then
        loss = math.min(loss, math.max(0, C.food.dailyCap - (d.foodLossToday or 0)))
    end
    if loss <= 0 then return 0 end
    d.foodLossToday = (d.foodLossToday or 0) + loss
    d.dentalHygiene = clamp01((d.dentalHygiene or 1) - loss)
    return loss
end

-- A brush is worth up to one brush (100 points): less if the last one was recent,
-- and nothing once the day holds as many points as it can count.
function R.brushValue(d, now)
    local value = math.min(1, recovered(d.lastBrushDoneTime, now, C.brushRecoveryHours) * R.mealBonus(d, now))
    local room = (C.rewardedBrushesPerDay * 100 - (d.brushPointsToday or 0)) / 100
    return math.max(0, math.min(value, room))
end

-- Brushes the day counts so far (200 points = 2).
function R.brushesCounted(d)
    return (d.brushPointsToday or 0) / 100
end

-- Any brush cleans the mouth and starts the recovery again. `effectiveness` is the
-- tools' quality; returns what the brush was worth (0 to 1).
function R.brush(d, now, effectiveness)
    local value = R.brushValue(d, now)
    d.lastBrushTime = now
    d.lastBrushDoneTime = now
    d.brushesToday = (d.brushesToday or 0) + 1
    if value > 0 then
        d.brushPointsToday = (d.brushPointsToday or 0) + value * 100
        if effectiveness then
            d.lastBrushEffectiveness = effectiveness
            if effectiveness > (d.bestEffToday or 0) then d.bestEffToday = effectiveness end
        end
    end
    return value
end

-- ================================================================== floss
-- What flossing is worth now, 0 to 1 (see recovered).
function R.flossValue(d, now)
    return math.min(1, recovered(d.lastFlossTime, now, C.flossRecoveryHours) * R.mealBonus(d, now))
end

-- Returns what it was worth (0 to 1); the hygiene gain (C.flossGain unless the floss
-- has its own) scales with it.
function R.flossWith(d, now, gain)
    local value = R.flossValue(d, now)
    d.lastFlossTime = now
    d.dentalHygiene = clamp01((d.dentalHygiene or 1) + (gain or C.flossGain) * value)
    return value
end

function R.floss(d, now) return R.flossWith(d, now, nil) end

-- =========================================================== daily rating
-- A good day (see brushesForGoodDay) protects the streak for the next day: one day
-- without enough brushing after it costs nothing, the second in a row does.
function R.streakProtected(d)
    return d.lastDayGood == true and (d.streakGameplay or 0) > 0
end

-- `brushes` is what the day counted, in brushes (points / 100). A small margin keeps
-- 0.999 from missing a threshold.
local function rateDay(d, brushes, worstLevel, bestEff)
    brushes = brushes + 0.005
    local protected = R.streakProtected(d)
    d.lastDayGood = brushes >= C.brushesForGoodDay
    if d.lastDayGood then
        d.streakGameplay = math.min((d.streakGameplay or 0) + 1, C.streakCap)
        d.streakDisplay = (d.streakDisplay or 0) + 1
        R.infectionDay(d, true, brushes >= C.brushesForGreatDay)
    else
        if brushes < C.brushesToAvoidDecline and not protected then
            d.streakGameplay = math.max((d.streakGameplay or 0) - 1, 0)
            d.streakDisplay = 0
        end
        R.infectionDay(d, false)
    end
    if worstLevel >= 2 then
        d.dentalHygiene = clamp01((d.dentalHygiene or 1) - (C.declinePerMouthLevel[worstLevel] or 0))
    end
    if brushes >= C.brushesForGoodDay and (d.streakGameplay or 0) >= C.goodDaysToImprove then
        local gain = C.gainPerGoodDay * (bestEff > 0 and bestEff or 1)
        if brushes >= C.brushesForGreatDay then gain = gain * C.greatDayMult end
        d.dentalHygiene = clamp01((d.dentalHygiene or 1) + gain)
    end
end

-- Rates every day that ended since the last call, counting only the brushes that
-- were spaced out (see R.brushValue). Returns the hygiene change.
function R.rollover(d, today)
    local last = d.lastRolloverDay
    if last == nil then d.lastRolloverDay = today; return 0 end
    local days = today - last
    if days <= 0 then return 0 end
    local before = d.dentalHygiene or 1
    rateDay(d, R.brushesCounted(d), d.worstLevelToday or 0, d.bestEffToday or 0)
    for _ = 2, days do rateDay(d, 0, 4, 0) end
    d.brushesToday, d.brushPointsToday = 0, 0
    d.worstLevelToday, d.bestEffToday = 0, 0
    d.foodLossToday = 0
    d.lastRolloverDay = today
    local change = (d.dentalHygiene or 1) - before
    if change > 0.001 then d.hygieneTrend = 1 elseif change < -0.001 then d.hygieneTrend = -1 end
    return change
end

-- ================================================================== teeth
function R.allTeethLost(d)
    return (d.teethPulled or 0) >= C.totalTeeth
end

-- Teeth lost, 0 to 1.
function R.teethLostShare(d)
    return math.min(1, (d.teethPulled or 0) / math.max(1, C.totalTeeth))
end

-- Too few teeth left to speak of teeth (sandbox ToothlessPercent, 50 by default):
-- the character speaks of their mouth, and can no longer floss or pick their teeth.
function R.toothless(d)
    return (d.teethPulled or 0) > 0 and R.teethLostShare(d) * 100 >= C.toothlessPercent - 1e-9
end

function R.hasTeethLeft(d)
    return (d.teethPulled or 0) < C.maxTeethLost
end

-- Risk grows with how far hygiene is below the threshold: a character climbing
-- back towards it sees the danger fade instead of a flat chance until they cross.
function R.riskChance(chance, threshold, hygiene)
    if threshold <= 0 or hygiene >= threshold then return 0 end
    return chance * clamp01((threshold - hygiene) / threshold)
end

-- Only neglect is punished: no new cavity or infection the day after a good day,
-- so a character brushing well while hygiene climbs back up is left alone.
function R.onGoodStreak(d)
    return d.lastDayGood == true
end

-- ================================================================ cavities
function R.cavityRisk(d, now, rand)
    local cav = C.cavity
    if not cav.enabled or (d.cavityStage or 0) > 0 or not R.hasTeethLeft(d) then return false end
    if d.cavityGraceUntil and now < d.cavityGraceUntil then return false end
    if R.onGoodStreak(d) then return false end
    if d.lastDentalCheck and now - d.lastDentalCheck < cav.checkHours then return false end
    d.lastDentalCheck = now
    if rand() < R.riskChance(cav.chance, cav.threshold, d.dentalHygiene or 1) then
        d.cavityStage, d.cavityStageTime = 1, now
        return true
    end
    return false
end

-- Returns "advanced" or "deadTooth" when something happened.
function R.cavityProgress(d, now)
    local stage = d.cavityStage or 0
    if stage <= 0 then return nil end
    local started = d.cavityStageTime or now
    if stage >= 4 then
        if now - (d.deadToothInfectTime or started) >= C.cavity.stageHours then
            d.deadToothInfectTime = now
            return "deadTooth"
        end
    elseif now - started >= C.cavity.stageHours then
        d.cavityStage, d.cavityStageTime = stage + 1, now
        return "advanced"
    end
    return nil
end

-- A treated cavity leaves a grace period before the next one can start.
local function endCavity(d, now)
    d.cavityStage, d.cavityStageTime, d.deadToothInfectTime = 0, nil, nil
    d.cavityGraceUntil = now + C.cavity.graceHours
    d.lastDentalCheck = now
end

function R.clearCavity(d, now) endCavity(d, now) end

function R.extractTooth(d, now)
    d.teethPulled = math.min((d.teethPulled or 0) + 1, C.maxTeethLost)
    d.lastExtractionTime = now
    endCavity(d, now)
    return d.teethPulled
end

-- =============================================================== infection
local function enterInfection(d, stage, now)
    local wasLethal = (d.infectionStage or 0) >= 4
    d.infectionStage, d.infectionStageTime = stage, now
    d.infectionHealing = 0
    d.infectionUsedAntibiotics = false
    if stage >= 4 then
        d.infectionLosingHealth = true
        if not wasLethal or d.lethalCyclesPassed == nil then d.lethalCyclesPassed = 0 end
    else
        d.infectionLosingHealth = false
        d.lethalCyclesPassed = nil
    end
end

function R.clearInfection(d)
    d.infectionStage, d.infectionStageTime = 0, nil
    d.infectionHealing = 0
    d.infectionUsedAntibiotics = false
    d.infectionLosingHealth = false
    d.lethalCyclesPassed = nil
end

function R.setInfection(d, stage, now)
    if stage <= 0 then R.clearInfection(d) else enterInfection(d, math.min(stage, 4), now) end
end

local function healValues(d)
    return C.infection.heal[d.infectionStage or 0] or {}
end

-- How far healing can go at this stage (upper layers may replace it).
function R.healCap(d)
    if (d.infectionStage or 0) >= 3 and not d.infectionUsedAntibiotics then
        return C.infection.capWithoutAntibiotics
    end
    return math.huge
end

local function addHealing(d, amount)
    if (d.infectionStage or 0) <= 0 then return end
    local h = math.max(0, (d.infectionHealing or 0) + amount)
    d.infectionHealing = math.min(h, R.healCap(d))
end

function R.infectionDay(d, good, great)
    if (d.infectionStage or 0) <= 0 then return end
    local heal = healValues(d)
    if good then
        local mult = great and C.greatDayMult or 1
        addHealing(d, (heal.good or 0) * C.infection.healGoodDayMult * mult)
    else
        addHealing(d, heal.bad or 0)
    end
end

-- Returns "effective", "ineffective" (taken too soon) or nil (no infection).
function R.antibiotics(d, now)
    if (d.infectionStage or 0) <= 0 then return nil end
    local last = d.infectionLastAntibiotics
    if last and now - last < C.infection.antibioticsCooldownHours then return "ineffective" end
    d.infectionUsedAntibiotics = true
    d.infectionLastAntibiotics = now
    addHealing(d, (healValues(d).antibiotics or 0) * C.infection.healAntibioticsMult)
    return "effective"
end

function R.infectionRisk(d, now, rand)
    local inf = C.infection
    if not inf.enabled or (d.infectionStage or 0) > 0 then return false end
    if R.onGoodStreak(d) then return false end
    if d.lastInfectionCheck and now - d.lastInfectionCheck < inf.checkHours then return false end
    d.lastInfectionCheck = now
    if rand() < R.riskChance(inf.chance, inf.threshold, d.dentalHygiene or 1) then
        enterInfection(d, 1, now)
        return true
    end
    return false
end

local function worsen(d, now)
    local stage = d.infectionStage or 0
    if stage < 4 then
        enterInfection(d, stage + 1, now)
    else
        d.lethalCyclesPassed = (d.lethalCyclesPassed or 0) + 1
        d.infectionStageTime, d.infectionHealing = now, 0
        d.infectionUsedAntibiotics = false
    end
end

local function regress(d, now)
    local stage = d.infectionStage or 0
    if stage <= 1 then R.clearInfection(d) else enterInfection(d, stage - 1, now) end
end

-- A dead tooth feeds the infection, starting one if needed.
function R.deadTooth(d, now)
    if not C.infection.enabled then return end
    local stage = d.infectionStage or 0
    if stage <= 0 then enterInfection(d, 1, now)
    elseif stage < 4 then enterInfection(d, stage + 1, now)
    else d.lethalCyclesPassed = (d.lethalCyclesPassed or 0) + 1 end
end

-- After a botched operation, the worse the result the likelier an infection.
function R.critFailInfection(d, result, now, rand)
    if not C.infection.enabled or (d.infectionStage or 0) > 0 then return false end
    local risk = clamp01((0.2 - (result or 0)) / 0.2 * C.infection.critFailRiskMult)
    if rand() < risk then enterInfection(d, 1, now); return true end
    return false
end

-- Healing and end of cycle. Returns "improved", "cured" or nil.
function R.infectionProgress(d, now, rand)
    local stage = d.infectionStage or 0
    if stage <= 0 then return nil end
    if (d.infectionHealing or 0) >= 1 then
        regress(d, now)
        return (d.infectionStage or 0) > 0 and "improved" or "cured"
    end
    if now - (d.infectionStageTime or now) < C.infection.cycleHours then return nil end
    local h, r = d.infectionHealing or 0, rand()
    if h >= 0.9 then
        if r < (h - 0.9) / 0.1 then regress(d, now) else d.infectionHealing, d.infectionStageTime = 0, now end
    elseif h >= 0.5 then
        if r < (0.9 - h) / 0.4 then worsen(d, now) else d.infectionHealing, d.infectionStageTime = 0, now end
    else
        worsen(d, now)
    end
    if (d.infectionStage or 0) < stage then
        return (d.infectionStage or 0) > 0 and "improved" or "cured"
    end
    return nil
end

function R.infectionKills(d)
    local n = C.infection.cyclesBeforeDeath
    return (d.infectionStage or 0) >= 4 and n >= 0 and (d.lethalCyclesPassed or 0) >= n
end

-- ============================================================ phantom pain
function R.phantomTarget(d)
    local lost = d.teethPulled or 0
    if lost <= 0 or C.maxTeethLost <= 0 then return 0 end
    local frac = lost / C.maxTeethLost
    if frac <= 0.25 then return 1 elseif frac <= 0.50 then return 2 elseif frac <= 0.75 then return 3 end
    return 4
end

function R.setPhantom(d, stage, now)
    if stage <= 0 then
        d.phantomStage, d.phantomTarget, d.phantomPhase, d.phantomPhaseTime = 0, nil, nil, nil
        return
    end
    d.phantomTarget, d.phantomStage = math.min(stage, 4), math.min(stage, 4)
    d.phantomPhase, d.phantomPhaseTime = "peak", now
end

-- Phantom pain fades in the weeks after the last extraction (1 right after it, 0 once
-- it has faded). Teeth lost before this was tracked count as long gone.
function R.phantomFade(d, now)
    local days = C.phantom.fadeDays
    if days <= 0 then return 1 end
    local last = d.lastExtractionTime
    if not last then return 0 end
    return clamp01(1 - (now - last) / (days * 24))
end

function R.phantomRisk(d, now, rand)
    local ph = C.phantom
    if not ph.enabled or (d.phantomStage or 0) > 0 then return false end
    if d.lastPhantomCheck and now - d.lastPhantomCheck < ph.checkHours then return false end
    d.lastPhantomCheck = now
    local target = R.phantomTarget(d)
    if target <= 0 or rand() >= ph.chance * R.phantomFade(d, now) then return false end
    d.phantomTarget, d.phantomStage = target, 1
    d.phantomPhase, d.phantomPhaseTime = target > 1 and "prog" or "peak", now
    return true
end

-- Episodes ramp up to their target, hold, then fade away on their own.
function R.phantomProgress(d, now)
    if (d.phantomStage or 0) <= 0 then return end
    local ph = C.phantom
    local elapsed = now - (d.phantomPhaseTime or now)
    if d.phantomPhase == "prog" then
        if elapsed >= ph.stepHours * ph.progressionMult then
            d.phantomStage, d.phantomPhaseTime = d.phantomStage + 1, now
            if d.phantomStage >= (d.phantomTarget or 1) then
                d.phantomStage, d.phantomPhase = d.phantomTarget or d.phantomStage, "peak"
            end
        end
    elseif d.phantomPhase == "peak" then
        if elapsed >= ph.stepHours * ph.peakMult then d.phantomPhase, d.phantomPhaseTime = "regress", now end
    elseif elapsed >= ph.stepHours * ph.regressionMult then
        d.phantomStage, d.phantomPhaseTime = d.phantomStage - 1, now
        if d.phantomStage <= 0 then R.setPhantom(d, 0, now) end
    end
end

-- ============================================================= operations
R.OPS = {
    scrape  = { id = "scrape",  stages = { true, false, false, false }, needsMirror = true, needsLight = true },
    extract = { id = "extract", stages = { true, true, true, true },    needsMirror = false, needsLight = false },
}

function R.opAllowed(d, op)
    local def = R.OPS[op]
    local stage = d.cavityStage or 0
    return def ~= nil and stage > 0 and def.stages[stage] == true
end

-- Success roll: mostly First Aid between the minimum and recommended level, partly luck.
-- `bonus` (operating on someone else) is extra luck: it adds exactly that much to the
-- chance of success (0.5 = +50 points), and makes a critical success likelier too.
function R.opResult(op, firstAid, rand, bonus)
    local o = C.ops
    local minL, recL = o.firstAidMin[op] or 0, o.firstAidRec[op] or 1
    local skill = 1
    if recL > minL then skill = 0.4 + 0.6 * clamp01((firstAid - minL) / (recL - minL)) end
    local result = o.skillWeight * skill + (1 - o.skillWeight) * (rand() + (bonus or 0))
    return clamp01(result * o.successMult)
end

-- Chance that an attempt at this First Aid level succeeds (same formula, luck averaged).
function R.opSuccessChance(op, firstAid, bonus)
    local o = C.ops
    if not o.canFail then return 1 end
    if o.successMult <= 0 then return 0 end
    local base = R.opResult(op, firstAid, function() return 0 end) / o.successMult
    local luck = 1 - o.skillWeight
    local need = 0.5 / o.successMult
    if luck <= 0 then return base >= need and 1 or 0 end
    return clamp01(1 - (need - base) / luck + (bonus or 0))
end

-- The First Aid level to recommend: the lowest one giving at least `target` (90 %)
-- chance of success with this bonus. If no level gets there, the lowest one giving
-- the best chance there is (the skill counts fully from firstAidRec on).
R.RECOMMENDED_CHANCE = 0.90
function R.recommendedFirstAid(op, bonus, target)
    target = target or R.RECOMMENDED_CHANCE
    local o = C.ops
    local minL = o.firstAidMin[op] or 0
    local topL = math.max(minL, o.firstAidRec[op] or minL, 0)
    for level = minL, topL do
        if R.opSuccessChance(op, level, bonus) >= target - 1e-9 then return level end
    end
    local best, bestChance = topL, R.opSuccessChance(op, topL, bonus)
    for level = topL - 1, minL, -1 do
        if R.opSuccessChance(op, level, bonus) >= bestChance - 1e-9 then best = level end
    end
    return best
end

-- <0.2 critical failure, <0.5 failure, <0.8 success, otherwise critical success.
function R.opTier(result)
    if not C.ops.canFail and result < 0.5 then return "success" end
    if result < 0.2 then return "critfail" end
    if result < 0.5 then return "fail" end
    if result < 0.8 then return "success" end
    return "critsuccess"
end

local function setOpPain(d, now, initial, burstHours, sustained, sustainedHours)
    local m = C.ops.painMult
    d.opPainBurstPain, d.opPainBurstUntil = (initial or 0) * m, now + (burstHours or 0)
    d.opPainSustainedPain, d.opPainSustainedUntil = (sustained or 0) * m, now + (sustainedHours or 0)
end

-- Applies an operation's outcome. Returns achieved, teeth lost, stress to add.
function R.applyOp(d, op, tier, now)
    local o = C.ops
    local achieved = tier == "success" or tier == "critsuccess"
    local lost = d.teethPulled or 0
    if achieved then
        if op == "extract" then lost = R.extractTooth(d, now) else R.clearCavity(d, now) end
        local p = o.pain[op]
        local m = tier == "critsuccess" and o.critSuccess[op] or { painMult = 1, timeMult = 1 }
        setOpPain(d, now, p.initial * m.painMult, p.burstHours * m.timeMult,
                  p.sustained * m.painMult, p.sustainedHours * m.timeMult)
        return true, lost, 0
    end
    local f = tier == "critfail" and o.critFail or o.fail
    setOpPain(d, now, f.initial, f.burstHours, f.sustained, f.sustainedHours)
    return false, lost, f.stress * o.stressMult
end

-- ========================================================= pain and mood
local function opPain(d, now)
    local untilT = math.max(d.opPainBurstUntil or 0, d.opPainSustainedUntil or 0)
    if untilT <= 0 then return 0 end
    if now >= untilT then
        d.opPainBurstPain, d.opPainBurstUntil, d.opPainSustainedPain, d.opPainSustainedUntil = nil, nil, nil, nil
        return 0
    end
    if d.opPainBurstUntil and now < d.opPainBurstUntil then return d.opPainBurstPain or 0 end
    return d.opPainSustainedPain or 0
end

local function hygieneBand(d)
    local h = d.dentalHygiene or 1
    for _, band in ipairs(C.hygieneBands) do
        if h < band.below then return band end
    end
    return nil
end

-- Head pain the mouth causes right now: the strongest source wins.
function R.painTarget(d, now)
    local pain = 0
    local band = hygieneBand(d)
    if band then pain = band.pain * C.hygienePainMult end
    if C.cavity.enabled then pain = math.max(pain, C.cavity.painByStage[d.cavityStage or 0] or 0) end
    pain = math.max(pain, (C.phantom.painByStage[d.phantomStage or 0] or 0))
    pain = math.max(pain, opPain(d, now))
    local infection = (C.infection.painByStage[d.infectionStage or 0] or 0) * C.infection.painMult
    return math.max(pain, infection)
end

-- Unhappiness added every 10 minutes by the mouth state and long-term hygiene.
function R.unhappyPerTick(d, now)
    local amount = (C.mouthUnhappy[R.mouthLevel(d, now)] or 0) * C.mouthUnhappyMult
    local band = hygieneBand(d)
    if band then amount = amount + band.unhappy * C.hygieneUnhappyMult end
    return amount
end

-- An infection keeps unhappiness at least this high.
function R.infectionUnhappyFloor(d)
    return (C.infection.unhappyByStage[d.infectionStage or 0] or 0) * C.infection.unhappyMult
end

-- ========================================================== check teeth
R.TIERS = {
    { min = 0.90, name = "pristine" }, { min = 0.70, name = "healthy" }, { min = 0.50, name = "fair" },
    { min = 0.30, name = "poor" }, { min = 0.10, name = "bad" }, { min = 0.00, name = "rotting" },
}

function R.hygieneTier(d)
    local h = d.dentalHygiene or 1
    for _, t in ipairs(R.TIERS) do
        if h >= t.min then return t.name end
    end
    return "rotting"
end

-- What the character tells themselves after checking their teeth, or nil when all is
-- well: "cavityScrape", "cavityExtract", "routine", "keepUp" or "onTrack".
function R.checkAdvice(d)
    local stage = d.cavityStage or 0
    if stage == 1 then return "cavityScrape" elseif stage > 1 then return "cavityExtract" end
    if (d.dentalHygiene or 1) >= 0.70 and d.hygieneTrend ~= -1 then return nil end
    if R.brushesCounted(d) + 0.005 < C.brushesForGoodDay then return "routine" end
    if (d.streakGameplay or 0) + 1 < C.goodDaysToImprove then return "keepUp" end
    return "onTrack"
end
