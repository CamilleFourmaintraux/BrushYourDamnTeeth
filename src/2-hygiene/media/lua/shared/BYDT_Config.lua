-- Hygiene settings: defaults, overridden by SandboxVars.BYDT (BYDT.Config.load()).
-- Shared: the server runs the rules, the client shows moodles and menus.
BYDT = BYDT or {}
BYDT.Config = BYDT.Config or {}
local C = BYDT.Config

-- ------------------------------------------------------------- mouth state
-- Days since the last brush at which the mouth-state moodle reaches each level.
C.mouthDays = { 2, 3, 4, 5 }
C.mouthStateEnabled = true

-- Unhappiness added every 10 minutes per mouth-state level (a visible moodle).
-- Long-term hygiene has no direct effect by default: it only drives the risk of
-- cavities and infections, which have their own moodles. Servers can turn the
-- hygiene bands' unhappiness and head pain back on (sandbox multipliers).
C.mouthUnhappy = { 0, 0.15, 0.30, 0.50 }
C.hygieneBands = {
    { below = 0.10, unhappy = 0.60, pain = 45 },
    { below = 0.30, unhappy = 0.30, pain = 20 },
    { below = 0.50, unhappy = 0.15, pain = 0 },
}
C.mouthUnhappyMult = 1.0
C.hygieneUnhappyMult = 0.0
C.hygienePainMult = 0.0

-- --------------------------------------------------------------- brushing
-- noPaste stands in for the toothpaste when brushing without any.
C.efficiency = { finger = 0.50, Toothbrush = 1.00, Toothpaste = 1.00, noPaste = 0.00 }
C.brushWeight, C.pasteWeight = 0.70, 0.30
C.waterBonus = 0.10
C.effMin, C.effMax = 0.50, 1.20
C.waterLitres = 0.05
C.allowTaintedWater = false

C.toothpasteUses = 100        -- brushes per tube
C.toothbrushUses = 60         -- brushes before a toothbrush wears out

-- Other toothbrush and toothpaste types, added by upper layers:
-- [itemType] = { efficiency = 0..1, uses = brushes per item }.
C.extraToothbrushes = {}
C.extraToothpastes = {}

-- Efficiency and uses of a toothbrush or toothpaste type.
function C.toothbrushDef(itemType)
    return C.extraToothbrushes[itemType]
        or { efficiency = C.efficiency.Toothbrush, uses = C.toothbrushUses }
end
function C.toothpasteDef(itemType)
    return C.extraToothpastes[itemType]
        or { efficiency = C.efficiency.Toothpaste, uses = C.toothpasteUses }
end

-- Functions run at the end of C.load(sv), for upper layers' own options.
C.loaders = {}

-- Homemade toothpaste from vanilla items, so brushing never depends on finding
-- toothpaste. Water is required (not a bonus) and always used. Efficiency stands in
-- for the toothpaste's; uses = brushes per item. Each brush visibly uses some of it:
-- a dose of baking soda, a point of the salt's food value, some of the charcoal's weight.
C.homemade = {
    BakingSoda      = { efficiency = 0.80, uses = 10 },
    Salt            = { efficiency = 0.60, uses = 10 },
    Charcoal        = { efficiency = 0.60, uses = 10 },
    CharcoalCrafted = { efficiency = 0.60, uses = 10 },
    MintHerb        = { efficiency = 0.40, uses = 2 },
    MintHerbDried   = { efficiency = 0.40, uses = 2 },
}

-- Brushes one homemade item gives, with the sandbox multiplier.
function C.homemadeUses(def)
    return math.max(1, math.floor(def.uses * C.homemadeUsesMult + 0.5))
end
C.homemadeEffMult = 1.0
-- Unhappiness from brushing straight from a substitute (the full edition sets it).
C.substituteUnhappiness = 0
C.homemadeUsesMult = 1.0
-- Sandbox switch: brushing straight from these items (on by default).
C.substitutesEnabled = true

-- The substitute definition of an item type, nil if not one (or switched off).
function C.substitute(itemType)
    if not C.substitutesEnabled then return nil end
    return C.homemade[itemType]
end

-- Daily rating: enough brushes make a good day; good days in a row raise hygiene.
C.dayStartHour = 4           -- when a dental day ends (the game's own day turns at 7:00)
C.brushesForGoodDay = 2
-- A great day (three brushes a few hours apart) improves hygiene more and heals a
-- mouth infection faster: 0 brushes worsen, 1 keeps, 2 improve, 3 improve a lot.
C.brushesForGreatDay = 3
C.greatDayMult = 1.5
C.brushesToAvoidDecline = 1          -- sandbox MinBrushesForGoodDay ("brushes to keep the streak")
C.rewardedBrushesPerDay = 3        -- most brushes (100 points each) a day can count
C.brushRecoveryHours = 6           -- a brush is worth nothing right after the last one, a full brush after this
C.declinePerMouthLevel = { [2] = 0.03, [3] = 0.06, [4] = 0.10 }
C.gainPerGoodDay = 0.05
C.goodDaysToImprove = 2
C.streakCap = 3

C.startingHygiene = "random_pristine_fair"
C.hygieneTiers = { pristine = 1.00, healthy = 0.80, fair = 0.60, poor = 0.40, bad = 0.20, rotting = 0.00 }

-- ------------------------------------------------------------------ floss
C.flossUses = 15
C.flossGain = 0.08
-- Other floss types, added by upper layers: [itemType] = { gain = hygiene, uses = per item }.
C.extraFloss = {}
function C.flossDef(itemType)
    return C.extraFloss[itemType] or { gain = C.flossGain, uses = C.flossUses }
end
-- Eating or drinking anything but water dirties the teeth a little (sugary food and
-- drinks count double), at most dailyCap a day. Brushing or flossing soon after a
-- meal works better: their worth is multiplied by bonusMult (never above a full one).
C.food = {
    loss = 0.005,
    sugaryMult = 2.0,
    dailyCap = 0.03,
    sugaryOnly = false,
    bonusMult = 1.5,
    bonusHours = 1.0,
}
C.flossRecoveryHours = 20         -- flossing is worth nothing right after, fully again after this

-- ----------------------------------------------------------- first aid xp
C.xp = { brush = 0, floss = 5, scrape = 50, extract = 20 }

-- ---------------------------------------------------------------- cavities
C.cavity = {
    enabled = true,
    threshold = 0.50,         -- hygiene below which cavities can start
    checkHours = 6,
    chance = 0.15,            -- chance per check at hygiene 0; scales down to 0 at the threshold
    graceHours = 72,          -- no new cavity this long after a successful treatment
    stageHours = 96,
    painByStage = { 12, 25, 45, 80 },
}
C.totalTeeth = 32
C.maxTeethLost = 32
C.startingTeethLost = 0
-- From this share of teeth lost (percent), the character speaks of their mouth, and
-- flossing and toothpicks stop.
C.toothlessPercent = 50

-- ---------------------------------------------------------- phantom pain
C.phantom = {
    enabled = true,
    checkHours = 6,
    chance = 0.10,
    stepHours = 2.0,
    progressionMult = 0.5,
    peakMult = 1.5,
    regressionMult = 1.0,
    painByStage = { 12, 25, 45, 80 },
    fadeDays = 14,            -- episodes stop this many days after the last extraction (0 = never)
}

-- -------------------------------------------------------------- infection
C.infection = {
    enabled = true,
    threshold = 0.30,
    checkHours = 6,
    chance = 0.10,            -- like cavities, scales with how far below the threshold
    cycleHours = 96,
    clinicalNamesFirstAid = 4,
    -- Healing score per stage: a full point regresses the infection one stage.
    -- A moderate infection heals in about four good days, within one cycle.
    heal = {
        { good = 0.50, bad = -0.25, antibiotics = 3.00 },
        { good = 0.30, bad = -0.10, antibiotics = 1.50 },
        { good = 0.05, bad = -0.05, antibiotics = 0.50 },
        { good = 0.01, bad = -0.01, antibiotics = 0.40 },
    },
    -- Without antibiotics, a severe or lethal infection can't heal past this score.
    capWithoutAntibiotics = 0.80,
    antibioticsCooldownHours = 4,
    painByStage = { 3, 12, 28, 50 },
    unhappyByStage = { 8, 20, 42, 68 },
    lethalHealthLoss = 0.15,  -- per 10 minutes
    lethalAntibioticSlow = 0.4,
    cyclesBeforeDeath = -1,
    spreadCycles = 1,
    critFailRiskMult = 1.0,
    lethalLossMult = 1.0,
    painMult = 1.0,
    unhappyMult = 1.0,
    healAntibioticsMult = 1.0,
    healGoodDayMult = 1.0,
}

-- ------------------------------------------------------------- operations
C.ops = {
    canFail = true,
    disinfection = "any",     -- none, dressing, liquid, any
    requireMirror = true,
    mirrorRadius = 3,
    -- Operating on someone else (with their consent) is easier than on yourself:
    -- this much is added to the chance of success (0.25 = +25 points).
    otherBonus = 0.25,
    skillWeight = 0.70,
    successMult = 1.0,
    painMult = 1.0,
    stressMult = 1.0,
    firstAidMin = { scrape = 1, extract = 0 },
    firstAidRec = { scrape = 3, extract = 2 },
    time = { scrape = 400, extract = 310 },
    pain = {
        scrape  = { initial = 15, burstHours = 1, sustained = 0,  sustainedHours = 0 },
        extract = { initial = 90, burstHours = 2, sustained = 45, sustainedHours = 72 },
    },
    critSuccess = {
        scrape  = { painMult = 0.0, timeMult = 0.0 },
        extract = { painMult = 0.6, timeMult = 0.5 },
    },
    fail     = { initial = 15, burstHours = 0.5, sustained = 0,  sustainedHours = 0,  stress = 0.10 },
    critFail = { initial = 60, burstHours = 1.5, sustained = 30, sustainedHours = 24, stress = 0.45 },
}

-- How players are named to each other (asking to operate, results): the username
-- shown above their head, or the character's name for roleplay servers.
C.nameStyle = "username"

local function trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

-- "cam3_ha", "John", "Smith", "John Smith", "John [cam3_ha]"... (see C.nameStyle).
-- Falls back to the username when the character has no such name.
function C.playerName(player, style)
    style = style or C.nameStyle
    local user = ""
    pcall(function() user = trim(player:getUsername()) end)
    if user == "" then pcall(function() user = trim(player:getDisplayName()) end) end
    if style == "username" then return user end
    local first, last = "", ""
    pcall(function()
        local desc = player:getDescriptor()
        first, last = trim(desc:getForename()), trim(desc:getSurname())
    end)
    local name
    if style == "first" or style == "first_user" then name = first
    elseif style == "last" or style == "last_user" then name = last
    else name = trim(first .. " " .. last) end
    if name == "" then return user end
    if string.sub(style, -5) == "_user" and user ~= "" and user ~= name then
        return name .. " [" .. user .. "]"
    end
    return name
end

-- --------------------------------------------------------------- loading
local function clamp(v, lo, hi)
    if v < lo then return lo elseif v > hi then return hi end
    return v
end

local STARTING = { "random", "random_pristine_fair", "random_healthy_bad", "random_poor_rotting",
                   "pristine", "healthy", "fair", "poor", "bad", "rotting" }
local DISINFECTION = { "none", "dressing", "liquid", "any" }
local SPEEDS = { 0.5, 1.0, 1.5, 2.0, 3.0, 4.0 }
local OTHER_BONUS = { 0, 0.10, 0.25, 0.40, 0.50, 0.60, 0.75, 0.90, 1.0 }
local NAME_STYLES = { "username", "first", "last", "full", "first_user", "last_user", "full_user" }

function C.load()
    local sv = SandboxVars and SandboxVars.BYDT
    if not sv then return end
    local function num(key, current)
        local v = sv[key]
        if type(v) == "number" then return v end
        return current
    end
    local function bool(key, current)
        if sv[key] == nil then return current end
        return sv[key] == true
    end

    local first, step = num("DaysToFirstBadLevel", 2), num("DaysPerLevel", 1)
    C.mouthDays = { first, first + step, first + step * 2, first + step * 3 }
    C.mouthStateEnabled = bool("MouthStateEnabled", C.mouthStateEnabled)
    C.mouthUnhappyMult = num("MouthStateUnhappiness", C.mouthUnhappyMult)
    C.hygieneUnhappyMult = num("DentalHygieneUnhappiness", C.hygieneUnhappyMult)
    C.hygienePainMult = num("DentalHygienePain", C.hygienePainMult)

    C.efficiency.finger = num("FingerEfficiency", C.efficiency.finger)
    C.efficiency.Toothbrush = num("ToothbrushEfficiency", C.efficiency.Toothbrush)
    C.efficiency.Toothpaste = num("ToothpasteEfficiency", C.efficiency.Toothpaste)
    C.efficiency.noPaste = num("NoToothpasteEfficiency", C.efficiency.noPaste)
    local ratio = clamp(num("BrushToPasteWeightRatio", 70), 0, 100) / 100
    local effMin, effMax = num("EffMinClamp", 0.5), num("EffMaxClamp", 1.2)
    if effMax <= effMin then
        print(string.format("[BYDT] EffMaxClamp (%.2f) must be above EffMinClamp (%.2f): using 0.50-1.20", effMax, effMin))
        effMin, effMax = 0.5, 1.2
    end
    C.brushWeight, C.pasteWeight = ratio, 1 - ratio
    C.effMin, C.effMax = effMin, effMax
    C.waterBonus = num("WaterBonusAmount", C.waterBonus)
    C.waterLitres = num("WaterPerBrushML", 50) / 1000
    C.allowTaintedWater = bool("AllowTaintedWater", C.allowTaintedWater)
    C.toothpasteUses = math.max(1, num("ToothpasteUses", C.toothpasteUses))
    C.toothbrushUses = math.max(1, num("ToothbrushCondition", C.toothbrushUses))
    C.homemadeEffMult = num("ToothpasteSubstituteEfficiency", C.homemadeEffMult)
    C.homemadeUsesMult = math.max(0.05, num("ToothpasteSubstituteUses", C.homemadeUsesMult))
    C.substitutesEnabled = bool("ToothpasteSubstitutesEnabled", C.substitutesEnabled)

    C.brushesToAvoidDecline = num("MinBrushesForGoodDay", C.brushesToAvoidDecline)
    C.rewardedBrushesPerDay = num("DailyBrushBonusLimit", C.rewardedBrushesPerDay)
    C.brushRecoveryHours = num("BrushRecoveryHours", C.brushRecoveryHours)
    C.streakCap = num("StreakCap", C.streakCap)
    C.startingHygiene = STARTING[num("StartingHygiene", 2)] or C.startingHygiene

    C.flossUses = math.max(1, num("FlossUses", C.flossUses))
    C.flossGain = num("FlossGain", C.flossGain)
    C.food.loss = num("FoodHygieneLoss", C.food.loss)
    C.food.sugaryMult = num("SugaryFoodLossMult", C.food.sugaryMult)
    C.food.dailyCap = num("FoodHygieneLossDailyCap", C.food.dailyCap)
    C.food.sugaryOnly = bool("FoodLossSugaryOnly", C.food.sugaryOnly)
    C.food.bonusMult = math.max(1, num("AfterMealBonus", C.food.bonusMult))
    C.food.bonusHours = num("AfterMealBonusHours", C.food.bonusHours)
    C.flossRecoveryHours = num("FlossRecoveryHours", C.flossRecoveryHours)

    C.xp.brush = num("FirstAidXpBrush", C.xp.brush)
    C.xp.floss = num("FirstAidXpFloss", C.xp.floss)
    C.xp.scrape = num("FirstAidXpScrape", C.xp.scrape)
    C.xp.extract = num("FirstAidXpExtract", C.xp.extract)

    local cav = C.cavity
    cav.enabled = bool("CavityEnabled", cav.enabled)
    cav.threshold = num("DentalRiskThreshold", cav.threshold)
    cav.checkHours = num("DentalRiskCheckHours", cav.checkHours)
    cav.chance = num("DentalRiskChance", cav.chance)
    cav.graceHours = num("CavityGraceHours", cav.graceHours)
    cav.stageHours = num("DentalStageProgressHours", cav.stageHours)
    C.totalTeeth = math.max(1, num("TotalTeeth", C.totalTeeth))
    C.maxTeethLost = clamp(num("MaxTeethPulledOut", C.maxTeethLost), 0, C.totalTeeth)
    C.startingTeethLost = clamp(num("StartingTeethPulled", C.startingTeethLost), 0, C.maxTeethLost)
    C.toothlessPercent = clamp(num("ToothlessPercent", C.toothlessPercent), 1, 100)

    local ph = C.phantom
    ph.enabled = bool("PhantomEnabled", ph.enabled)
    ph.chance = num("PhantomRiskChance", ph.chance)
    ph.checkHours = num("PhantomRiskCheckHours", ph.checkHours)
    ph.progressionMult = SPEEDS[num("PhantomProgressionSpeed", 1)] or ph.progressionMult
    ph.peakMult = SPEEDS[num("PhantomPeakDuration", 3)] or ph.peakMult
    ph.regressionMult = SPEEDS[num("PhantomRegressionSpeed", 2)] or ph.regressionMult
    ph.fadeDays = num("PhantomFadeDays", ph.fadeDays)

    local inf = C.infection
    inf.enabled = bool("InfectionEnabled", inf.enabled)
    inf.threshold = num("InfectionThreshold", inf.threshold)
    inf.chance = num("InfectionRiskChance", inf.chance)
    inf.checkHours = num("InfectionRiskCheckHours", inf.checkHours)
    inf.cycleHours = num("InfectionCycleHours", inf.cycleHours)
    inf.clinicalNamesFirstAid = num("InfectionTermFirstAidLevel", inf.clinicalNamesFirstAid)
    inf.antibioticsCooldownHours = num("InfectionAntibioticsCooldownHours", inf.antibioticsCooldownHours)
    inf.cyclesBeforeDeath = num("InfectionCyclesBeforeDeath", inf.cyclesBeforeDeath)
    inf.spreadCycles = num("InfectionSpreadCycles", inf.spreadCycles)
    inf.critFailRiskMult = num("CritFailInfectionRisk", inf.critFailRiskMult)
    inf.lethalLossMult = num("InfectionLethalLossMult", inf.lethalLossMult)
    inf.painMult = num("InfectionPainIntensity", inf.painMult)
    inf.unhappyMult = num("InfectionUnhappyIntensity", inf.unhappyMult)
    inf.healAntibioticsMult = num("InfectionHealAntibiotics", inf.healAntibioticsMult)
    inf.healGoodDayMult = num("InfectionHealGoodDay", inf.healGoodDayMult)

    local ops = C.ops
    ops.canFail = bool("OperationsCanFail", ops.canFail)
    ops.disinfection = DISINFECTION[num("OpDisinfection", 4)] or ops.disinfection
    ops.requireMirror = bool("OpRequireMirror", ops.requireMirror)
    ops.otherBonus = OTHER_BONUS[num("OpOtherPlayerBonus", 3)] or ops.otherBonus
    C.nameStyle = NAME_STYLES[num("PlayerNameStyle", 1)] or C.nameStyle
    ops.mirrorRadius = num("OpMirrorSearchRadius", ops.mirrorRadius)
    ops.skillWeight = clamp(num("OpSkillWeightPercent", 70) / 100, 0, 1)
    ops.successMult = num("OpSuccessMult", ops.successMult)
    ops.painMult = num("OpPainIntensity", ops.painMult)
    ops.stressMult = num("OpFailStressIntensity", ops.stressMult)
    ops.firstAidMin.scrape = num("OpScrapeFirstAidMin", ops.firstAidMin.scrape)
    ops.firstAidRec.scrape = num("OpScrapeFirstAidRec", ops.firstAidRec.scrape)
    ops.firstAidMin.extract = num("OpExtractFirstAidMin", ops.firstAidMin.extract)
    ops.firstAidRec.extract = num("OpExtractFirstAidRec", ops.firstAidRec.extract)
    ops.time.scrape = num("OpScrapeActionTime", ops.time.scrape)
    ops.time.extract = num("OpExtractActionTime", ops.time.extract)

    for _, loader in ipairs(C.loaders) do loader(sv, num, bool) end
end

C.load()
-- Sandbox values are only final once the save is loaded.
Events.OnInitGlobalModData.Add(C.load)
Events.OnGameStart.Add(C.load)
if Events.OnServerStarted then Events.OnServerStarted.Add(C.load) end
