-- Extended: makeshift and homemade toothbrushes and toothpastes, and fur.
-- Shared: the server uses the efficiency and uses, the client the menus.
BYDT = BYDT or {}
BYDT.Config = BYDT.Config or {}
local C = BYDT.Config

-- Defaults, overridden by the sandbox. Store-bought is 1.00 (60 brushes for a
-- toothbrush, 100 for a tube). Makeshift is a quick fix, homemade nearly as good.
C.extraToothbrushes = C.extraToothbrushes or {}
C.extraToothpastes = C.extraToothpastes or {}
C.extraToothbrushes.HomemadeToothbrush  = { efficiency = 0.90, uses = 40 }
C.extraToothbrushes.MakeshiftToothbrush = { efficiency = 0.70, uses = 20 }
C.extraToothpastes.HomemadeToothpaste   = { efficiency = 0.95, uses = 60 }
C.extraToothpastes.MakeshiftToothpaste  = { efficiency = 0.85, uses = 30 }

C.fur = {
    actionTime = 120,
    stress = 10,          -- added to the animal each time
    pigsOnly = false,
    -- Animal type keyword -> fur tuft; first match wins, birds never give any.
    byType = {
        { "rab",     "Base.FurTuft_Grey" },      -- rabbits: rabbuck, rabdoe, rabkitten
        { "ewe",     "Base.FurTuft_White" },
        { "ram",     "Base.FurTuft_White" },
        { "lamb",    "Base.FurTuft_White" },
        { "sheep",   "Base.FurTuft_White" },
        { "buck",    "Base.FurTuft_Brownlight" },
        { "doe",     "Base.FurTuft_Brownlight" },
        { "fawn",    "Base.FurTuft_Brownlight" },
        { "deer",    "Base.FurTuft_Brownlight" },
        { "raccoon", "Base.FurTuft_Grey" },
        { "mouse",   "Base.FurTuft_Grey" },
        { "rat",     "Base.FurTuft_Grey" },
    },
    default = "Base.FurTuft_Browndark",          -- pigs, cows and anything else
    birds = { "chick", "hen", "cockerel", "rooster", "turkey", "gobbler", "poult", "duck", "bird" },
}

local function loadExtended(sv, num, bool)
    local b, p = C.extraToothbrushes, C.extraToothpastes
    b.HomemadeToothbrush.efficiency = num("HomemadeToothbrushEfficiency", b.HomemadeToothbrush.efficiency)
    b.MakeshiftToothbrush.efficiency = num("MakeshiftToothbrushEfficiency", b.MakeshiftToothbrush.efficiency)
    p.HomemadeToothpaste.efficiency = num("HomemadeToothpasteEfficiency", p.HomemadeToothpaste.efficiency)
    p.MakeshiftToothpaste.efficiency = num("MakeshiftToothpasteEfficiency", p.MakeshiftToothpaste.efficiency)
    b.HomemadeToothbrush.uses = math.max(1, num("HomemadeToothbrushCondition", b.HomemadeToothbrush.uses))
    b.MakeshiftToothbrush.uses = math.max(1, num("MakeshiftToothbrushCondition", b.MakeshiftToothbrush.uses))
    p.HomemadeToothpaste.uses = math.max(1, num("HomemadeToothpasteUses", p.HomemadeToothpaste.uses))
    p.MakeshiftToothpaste.uses = math.max(1, num("MakeshiftToothpasteUses", p.MakeshiftToothpaste.uses))
    C.fur.actionTime = num("CollectFurActionTime", C.fur.actionTime)
    C.fur.stress = num("FurStressPerCollect", C.fur.stress)
    C.fur.pigsOnly = bool("RestrictFurCollectToPigs", C.fur.pigsOnly)
end

C.loaders = C.loaders or {}
table.insert(C.loaders, loadExtended)
if C.load then C.load() end

-- The animal's type in lower case ("" if unknown).
function C.animalType(animal)
    local ok, t = pcall(function() return animal:getAnimalType() end)
    return ok and t and string.lower(tostring(t)) or ""
end

-- The fur tuft this animal gives, nil if it gives none (birds, or not a pig
-- when the sandbox restricts it).
function C.furFor(animal)
    local t = C.animalType(animal)
    for _, w in ipairs(C.fur.birds) do
        if string.find(t, w, 1, true) then return nil end
    end
    local pig = string.find(t, "pig", 1, true) or string.find(t, "sow", 1, true)
        or string.find(t, "boar", 1, true) or string.find(t, "hog", 1, true)
    if C.fur.pigsOnly and not pig then return nil end
    for _, pair in ipairs(C.fur.byType) do
        if string.find(t, pair[1], 1, true) then return pair[2] end
    end
    return C.fur.default
end
