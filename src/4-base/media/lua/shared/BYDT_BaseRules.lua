-- Rules of the full edition: mouthwash, toothpicks and filling a cavity. Plain
-- functions on a character's data table, like BYDT_Rules.lua.
require "BYDT_Rules"
require "BYDT_BaseConfig"

local R = BYDT.Rules
local C = BYDT.Config

local function clamp01(x)
    if x < 0 then return 0 elseif x > 1 then return 1 end
    return x
end

for _, key in ipairs({ "infectionLastMouthwash", "lastPickTime" }) do
    table.insert(R.TIME_FIELDS, key)
end

-- ================================================================ filling
-- Stages 2 and 3: too deep to scrape, not dead yet.
R.OPS.fill = { id = "fill", stages = { false, true, true, false }, needsMirror = true, needsLight = true }

-- A filled cavity is advised over pulling the tooth while it can still be saved.
local baseAdvice = R.checkAdvice
function R.checkAdvice(d)
    local stage = d.cavityStage or 0
    if stage == 2 or stage == 3 then return "cavityFill" end
    return baseAdvice(d)
end

-- ============================================================== toothpick
-- Full value once per chewed meal, within C.pick.mealHours of it; otherwise
-- C.pick.withoutMeal (nothing is stuck between the teeth after soup).
function R.pickAfterMeal(d, now)
    local chewed = d.lastChewTime
    if not chewed or now < chewed or now - chewed > C.pick.mealHours then return false end
    return not d.lastPickTime or d.lastPickTime < chewed
end

function R.pickValue(d, now)
    if R.pickAfterMeal(d, now) then return 1 end
    return math.max(0, math.min(1, C.pick.withoutMeal))
end

function R.pick(d, now)
    local value = R.pickValue(d, now)
    d.lastPickTime = now
    d.dentalHygiene = clamp01((d.dentalHygiene or 1) + C.pick.gain * value)
    return value
end

-- ============================================================== mouthwash
-- Hygiene from mouthwash counts up to C.mouthwash.dailyLimit a dental day.
local function mouthwashDay(d, today)
    if d.mouthwashDay ~= today then
        d.mouthwashDay, d.mouthwashGainToday = today, 0
    end
end

-- 1 while a rinse still raises hygiene today, 0 once the day's limit is reached.
function R.mouthwashValue(d, today)
    mouthwashDay(d, today)
    return (d.mouthwashGainToday or 0) < C.mouthwash.dailyLimit and 1 or 0
end

-- Returns the hygiene gained. Every rinse takes a full rinse's share of the day's
-- limit (store mouthwash gain), so weaker rinses don't stack up to it.
function R.mouthwash(d, today, gain)
    if R.mouthwashValue(d, today) <= 0 then return 0 end
    d.dentalHygiene = clamp01((d.dentalHygiene or 1) + gain)
    d.mouthwashGainToday = (d.mouthwashGainToday or 0) + math.max(gain, C.mouthwash.items.Mouthwash.gain)
    return gain
end

-- Mouthwash counts for the stage it was used at: a new stage needs it again.
local function mouthwashUsedNow(d)
    return d.infectionMouthwashStage ~= nil and d.infectionMouthwashStage == (d.infectionStage or 0)
end

function R.healCap(d)
    local stage = d.infectionStage or 0
    if stage == 2 then
        return mouthwashUsedNow(d) and math.huge or C.infection.capModerateWithoutMouthwash
    end
    if stage >= 3 and not (mouthwashUsedNow(d) and d.infectionUsedAntibiotics) then
        return C.infection.capWithoutAntibiotics
    end
    return math.huge
end

-- Returns "effective", "ineffective" (rinsed too soon) or nil (no infection).
-- `heal` scales the healing (a swig of spirits helps half as much).
function R.mouthwashInfection(d, now, heal)
    local stage = d.infectionStage or 0
    if stage <= 0 then return nil end
    local last = d.infectionLastMouthwash
    if last and now - last < C.infection.mouthwashCooldownHours then return "ineffective" end
    d.infectionLastMouthwash = now
    d.infectionMouthwashStage = stage
    heal = (C.infection.healMouthwash[stage] or 0) * C.infection.healMouthwashMult * (heal or 1)
    d.infectionHealing = math.min(math.max(0, (d.infectionHealing or 0) + heal), R.healCap(d))
    return "effective"
end

-- ============================================================== old saves
local baseMigrate = R.migrate
function R.migrate(d)
    baseMigrate(d)
    -- 1.x: mouthwash was "used" for the current stage (reset on each new stage).
    if d.infectionUsedMouthwash ~= nil then
        if d.infectionUsedMouthwash == true and (d.infectionStage or 0) > 0 then
            d.infectionMouthwashStage = d.infectionStage
        end
        d.infectionUsedMouthwash = nil
    end
    d.infectionMouthwashCount = nil
end
