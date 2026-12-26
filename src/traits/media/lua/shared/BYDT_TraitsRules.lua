-- Brush Your Damn Teeth - Traits: what each trait changes, as plain values and functions
-- so they can be tested without the game. Works with any edition that has gameplay
-- (Only Vanilla Items, Light, Brush Your Damn Teeth, Experimental). Every value can be
-- changed on the sandbox page "Brush Your Damn Teeth - Traits" (SandboxVars.BYDTTraits).
BYDT = BYDT or {}
local T = {}
BYDT.Traits = T

-- Points each trait costs (positive traits) or gives (negative traits), as the player sees them.
T.POSITIVE = { goodbrusher = true, strongteeth = true, meticulousflosser = true }
T.POINTS = { goodbrusher = 3, badbrusher = 3, toothless = 8, strongteeth = 3, weakenamel = 3, sweettooth = 2,
             teethgrinder = 1, meticulousflosser = 1, negligentflosser = 1, dentophobia = 2 }
T.DENTIST_COST = 7 -- points taken compared with Unemployed (vanilla Doctor: 8)
T.DENTIST_FIRST_AID = 4
T.DENTIST_SHORT_BLADE = 1

-- Starting dental hygiene level of Good and Bad Brusher (C.hygieneTiers names).
T.START = { goodbrusher = "pristine", badbrusher = "poor" }
T.TIER_ORDER = { "pristine", "healthy", "fair", "poor", "bad", "rotting" }
-- Levels a smoker starts lower, and teeth a brawler starts without.
T.SMOKER_LEVELS, T.BRAWLER_TEETH = 1, 1
-- Few Teeth Left: teeth left at the start, from MIN to MAX; MAX -1 = one less than the toothless limit.
T.TOOTHLESS_MIN_LEFT, T.TOOTHLESS_MAX_LEFT = 0, -1
-- Hygiene loss per day (mouth state) and from food.
T.DECLINE = { goodbrusher = 0.75, badbrusher = 1.25 }
-- Hygiene lost to sugary food or drink.
T.SWEET_FOOD = 2.0
-- Chance of a new cavity or infection, and how long a cavity takes to get worse.
T.RISK = { strongteeth = 0.6, weakenamel = 1.5 }
T.CAVITY_STAGE_HOURS = { strongteeth = 1.5, weakenamel = 0.75 }
-- Hygiene gained by flossing.
T.FLOSS = { meticulousflosser = 1.5, negligentflosser = 0.5 }
-- Extra chance of success (0.15 = +15 points) for the one operating.
T.DENTIST_SELF, T.DENTIST_OTHER = 0.15, 0.30
T.PHOBIA_SELF = -0.15
-- Stress from an operation, for a patient afraid of the dentist; can they operate on others?
T.PHOBIA_STRESS, T.PHOBIA_CAN_OPERATE_OTHERS = 1.5, false
-- Grinding: asleep with at least this much stress (share of the maximum), every hour.
T.GRIND_STRESS, T.GRIND_LOSS, T.GRIND_PAIN = 0.5, 0.01, 15

-- ============================================================ sandbox
local SANDBOX_POINTS = { goodbrusher = "GoodBrusherPoints", badbrusher = "BadBrusherPoints",
    toothless = "FewTeethLeftPoints", strongteeth = "StrongTeethPoints", weakenamel = "WeakEnamelPoints",
    sweettooth = "SweetToothPoints", teethgrinder = "TeethGrinderPoints",
    meticulousflosser = "MeticulousFlosserPoints", negligentflosser = "NegligentFlosserPoints",
    dentophobia = "DentophobiaPoints" }

function T.load()
    local sv = SandboxVars and SandboxVars.BYDTTraits
    if not sv then return end
    local function num(key, current)
        local v = tonumber(sv[key])
        if v == nil then return current end
        return v
    end
    for key, option in pairs(SANDBOX_POINTS) do T.POINTS[key] = num(option, T.POINTS[key]) end
    T.DENTIST_COST = num("DentistCost", T.DENTIST_COST)
    T.DENTIST_FIRST_AID = num("DentistFirstAid", T.DENTIST_FIRST_AID)
    T.DENTIST_SHORT_BLADE = num("DentistShortBlade", T.DENTIST_SHORT_BLADE)
    T.START.goodbrusher = T.TIER_ORDER[num("GoodBrusherStart", 1)] or T.START.goodbrusher
    T.START.badbrusher = T.TIER_ORDER[num("BadBrusherStart", 4)] or T.START.badbrusher
    T.DECLINE.goodbrusher = num("GoodBrusherDecline", T.DECLINE.goodbrusher)
    T.DECLINE.badbrusher = num("BadBrusherDecline", T.DECLINE.badbrusher)
    T.SMOKER_LEVELS = num("SmokerLevelsLower", T.SMOKER_LEVELS)
    T.BRAWLER_TEETH = num("BrawlerTeethMissing", T.BRAWLER_TEETH)
    T.TOOTHLESS_MIN_LEFT = num("FewTeethLeftMin", T.TOOTHLESS_MIN_LEFT)
    T.TOOTHLESS_MAX_LEFT = num("FewTeethLeftMax", T.TOOTHLESS_MAX_LEFT)
    T.RISK.strongteeth = num("StrongTeethRisk", T.RISK.strongteeth)
    T.CAVITY_STAGE_HOURS.strongteeth = num("StrongTeethCavityTime", T.CAVITY_STAGE_HOURS.strongteeth)
    T.RISK.weakenamel = num("WeakEnamelRisk", T.RISK.weakenamel)
    T.CAVITY_STAGE_HOURS.weakenamel = num("WeakEnamelCavityTime", T.CAVITY_STAGE_HOURS.weakenamel)
    T.SWEET_FOOD = num("SweetToothSugar", T.SWEET_FOOD)
    T.GRIND_STRESS = num("TeethGrinderStress", T.GRIND_STRESS * 100) / 100
    T.GRIND_LOSS = num("TeethGrinderLoss", T.GRIND_LOSS)
    T.GRIND_PAIN = num("TeethGrinderPain", T.GRIND_PAIN)
    T.FLOSS.meticulousflosser = num("MeticulousFlosserGain", T.FLOSS.meticulousflosser)
    T.FLOSS.negligentflosser = num("NegligentFlosserGain", T.FLOSS.negligentflosser)
    T.PHOBIA_SELF = -num("DentophobiaSelfMalus", -T.PHOBIA_SELF * 100) / 100
    T.PHOBIA_STRESS = num("DentophobiaStress", T.PHOBIA_STRESS)
    if sv.DentophobiaCanOperateOthers ~= nil then T.PHOBIA_CAN_OPERATE_OTHERS = sv.DentophobiaCanOperateOthers == true end
    T.DENTIST_SELF = num("DentistSelfBonus", T.DENTIST_SELF * 100) / 100
    T.DENTIST_OTHER = num("DentistOtherBonus", T.DENTIST_OTHER * 100) / 100
end

-- The game's cost of one of these traits (positive: it costs points), or nil if not ours.
function T.cost(key)
    local points = T.POINTS[key]
    if points == nil then return nil end
    points = math.floor(points + 0.5)
    return T.POSITIVE[key] and points or -points
end

-- ============================================================ traits
-- [key] = trait, filled on first use (other mods' registries load first).
local traits
function T.traits()
    if traits then return traits end
    traits = {}
    for key, trait in pairs(BYDTTraitsRegistry or {}) do
        if key ~= "dentistProfession" then traits[key] = trait end
    end
    local ok, smoker = pcall(function() return CharacterTrait.SMOKER end)
    if ok then traits.smoker = smoker end
    local ok2, brawler = pcall(function() return CharacterTrait.BRAWLER end)
    if ok2 then traits.brawler = brawler end
    -- More Traits (Definitive): a tavern brawler lost a tooth too.
    if ToadTraitsRegistries and ToadTraitsRegistries.tavernbrawler then
        traits.tavernbrawler = ToadTraitsRegistries.tavernbrawler
    end
    return traits
end

-- Which of ours a trait is ("goodbrusher"...), or nil.
function T.keyOf(trait)
    if trait == nil then return nil end
    local name = tostring(trait)
    for key, registered in pairs(BYDTTraitsRegistry or {}) do
        if key ~= "dentistProfession" and (registered == trait or tostring(registered) == name) then return key end
    end
    return nil
end

function T.isDentist(player)
    local registered = BYDTTraitsRegistry and BYDTTraitsRegistry.dentistProfession
    if registered == nil then return false end
    local ok, profession = pcall(function() return player:getDescriptor():getCharacterProfession() end)
    return ok and profession ~= nil and (profession == registered or tostring(profession) == tostring(registered))
end

-- The character's traits that matter here: [key] = true.
function T.flags(player)
    local flags = {}
    if not player then return flags end
    for key, trait in pairs(T.traits()) do
        if trait and player:hasTrait(trait) then flags[key] = true end
    end
    -- The Dentist is a profession, with no trait of its own (like the game's professions).
    if T.isDentist(player) then flags.dentist = true end
    return flags
end

local function product(flags, table_)
    local m = 1
    for key, value in pairs(table_) do
        if flags and flags[key] then m = m * value end
    end
    return m
end

function T.declineMult(flags) return product(flags, T.DECLINE) end
function T.riskMult(flags) return product(flags, T.RISK) end
function T.cavityStageMult(flags) return product(flags, T.CAVITY_STAGE_HOURS) end
function T.flossMult(flags) return product(flags, T.FLOSS) end
function T.foodMult(flags, sugary)
    return T.declineMult(flags) * ((sugary and flags and flags.sweettooth) and T.SWEET_FOOD or 1)
end

-- Extra chance of success for the one operating (on themselves, or on someone else).
function T.opBonus(flags, onOther)
    local bonus = 0
    if flags.dentist then bonus = bonus + (onOther and T.DENTIST_OTHER or T.DENTIST_SELF) end
    if flags.dentophobia and not onOther then bonus = bonus + T.PHOBIA_SELF end
    return bonus
end

function T.blocksOperatingOthers(flags)
    return flags.dentophobia == true and not T.PHOBIA_CAN_OPERATE_OTHERS
end

local function clamp01(x) if x < 0 then return 0 elseif x > 1 then return 1 end return x end

-- Teeth left with Few Teeth Left: by default 0 to one less than the toothless limit
-- (32 teeth, toothless from 50 % lost: 0 to 15).
function T.toothlessTeethLeft(C, rand)
    local most = T.TOOTHLESS_MAX_LEFT
    if most < 0 then
        local limit = math.floor(C.totalTeeth * (100 - C.toothlessPercent) / 100 + 1e-9)
        most = limit - 1
    end
    most = math.max(0, math.min(most, C.totalTeeth))
    local least = math.max(0, math.min(T.TOOTHLESS_MIN_LEFT, most))
    return math.min(most, least + math.floor(rand() * (most - least + 1)))
end

-- A new character: hygiene and teeth from their traits (once, when the state is made).
function T.applyStart(d, flags, C, rand)
    local tiers = C.hygieneTiers
    local hygiene = d.dentalHygiene or 1
    if flags.goodbrusher then hygiene = tiers[T.START.goodbrusher] or tiers.pristine
    elseif flags.badbrusher then hygiene = tiers[T.START.badbrusher] or tiers.poor end
    if flags.smoker then hygiene = hygiene - T.SMOKER_LEVELS * (tiers.pristine - tiers.healthy) end
    d.dentalHygiene = clamp01(hygiene)
    local lost = d.teethPulled or 0
    if flags.toothless then
        lost = math.max(lost, C.totalTeeth - T.toothlessTeethLeft(C, rand))
    elseif flags.brawler or flags.tavernbrawler then
        lost = lost + T.BRAWLER_TEETH
    end
    d.teethPulled = math.max(0, math.min(lost, C.maxTeethLost))
end

T.load()
if Events then
    Events.OnInitGlobalModData.Add(T.load)
    Events.OnGameStart.Add(T.load)
end

return T
