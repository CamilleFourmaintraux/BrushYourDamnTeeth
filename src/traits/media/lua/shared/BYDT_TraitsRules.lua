-- Brush Your Damn Teeth - Traits: what each trait changes, as plain values and functions
-- so they can be tested without the game. Works with any edition that has gameplay
-- (Only Vanilla Items, Light, Brush Your Damn Teeth, Experimental).
BYDT = BYDT or {}
local T = {}
BYDT.Traits = T

-- Hygiene loss per day (mouth state) and from food.
T.DECLINE = { goodbrusher = 0.75, badbrusher = 1.25 }
-- Hygiene lost to sugary food or drink.
T.SWEET_FOOD = 2.0
-- Chance of a new cavity or infection, and how long a cavity takes to get worse.
T.RISK = { strongteeth = 0.6, weakenamel = 1.5 }
T.CAVITY_STAGE_HOURS = { strongteeth = 1.5, weakenamel = 0.75 }
-- Hygiene gained by flossing.
T.FLOSS = { meticulousflosser = 1.5 }
-- Extra chance of success (0.15 = +15 points) for the one operating.
T.DENTIST_SELF, T.DENTIST_OTHER = 0.15, 0.30
T.PHOBIA_SELF = -0.15
-- Stress from an operation, for a patient afraid of the dentist.
T.PHOBIA_STRESS = 1.5
-- Grinding: asleep with at least this much stress (share of the maximum), every hour.
T.GRIND_STRESS, T.GRIND_LOSS, T.GRIND_PAIN = 0.5, 0.01, 15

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

-- The character's traits that matter here: [key] = true.
function T.flags(player)
    local flags = {}
    if not player then return flags end
    for key, trait in pairs(T.traits()) do
        if trait and player:hasTrait(trait) then flags[key] = true end
    end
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

local function clamp01(x) if x < 0 then return 0 elseif x > 1 then return 1 end return x end

-- Teeth left with Few Teeth Left: 0 to one less than the toothless limit
-- (32 teeth, toothless from 50 % lost: 0 to 15).
function T.toothlessTeethLeft(C, rand)
    local limit = math.floor(C.totalTeeth * (100 - C.toothlessPercent) / 100 + 1e-9)
    local most = math.max(0, limit - 1)
    return math.min(most, math.floor(rand() * (most + 1)))
end

-- A new character: hygiene and teeth from their traits (once, when the state is made).
function T.applyStart(d, flags, C, rand)
    local tiers = C.hygieneTiers
    local hygiene = d.dentalHygiene or 1
    if flags.goodbrusher then hygiene = tiers.pristine elseif flags.badbrusher then hygiene = tiers.poor end
    if flags.smoker then hygiene = hygiene - (tiers.pristine - tiers.healthy) end
    d.dentalHygiene = clamp01(hygiene)
    local lost = d.teethPulled or 0
    if flags.toothless then
        lost = math.max(lost, C.totalTeeth - T.toothlessTeethLeft(C, rand))
    elseif flags.brawler or flags.tavernbrawler then
        lost = lost + 1
    end
    d.teethPulled = math.min(lost, C.maxTeethLost)
end

return T
