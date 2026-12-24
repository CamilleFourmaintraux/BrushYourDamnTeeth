-- Full edition loot: where its items spawn (sandbox chances, 0 = never) and how
-- worn they are when found. Same lists and defaults as 1.x.
if isClient() then return end
require "BYDT_Distribution"

-- Baking soda goes into toothpaste and mouthwash here: found more often.
table.insert(BYDT.LOOT_MULTIPLIERS, { item = "BakingSoda", key = "BakingSodaProcMultiplier", default = 1.5 })

local function sv(key, default)
    local v = SandboxVars and SandboxVars.BYDT and SandboxVars.BYDT[key]
    if type(v) == "number" then return v end
    return default
end

local BATHROOMS = { "BathroomCabinet", "BathroomCounter", "BathroomShelf" }
local KITCHENS = { "KitchenBaking", "KitchenDryFood" }
local GROCERY = { "GigamartBakingMisc", "GigamartDryGoods" }
local TOILETRIES = { "GigamartToiletries" }
local TOOTHPICK_PLACES = { "KitchenRandom", "BarCounterMisc" }
local MEDICAL = { "MedicalClinicTools", "MedicalStorageOutfit" }

local LOOT = {
    { item = "Base.HomemadeDentalFloss",  key = "HomemadeDentalFlossProcChance",  default = 0.0,  lists = BATHROOMS },
    { item = "Base.MakeshiftDentalFloss", key = "MakeshiftDentalFlossProcChance", default = 0.0,  lists = BATHROOMS },
    { item = "Base.ImprovisedToothpaste", key = "ImprovisedToothpasteProcChance", default = 0.0,  lists = BATHROOMS },
    { item = "Base.Toothpick",            key = "ToothpickProcChance",            default = 10.0, lists = TOOTHPICK_PLACES },
    { item = "Base.OilCoconut",           key = "CoconutOilKitchenProcChance",    default = 2.0,  lists = KITCHENS },
    { item = "Base.OilCoconut",           key = "CoconutOilShopProcChance",       default = 1.6,  lists = GROCERY },
    { item = "Base.OilCoconut",           key = "CoconutOilBathroomProcChance",   default = 0.7,  lists = BATHROOMS },
    { item = "Base.Mouthwash",            key = "MouthwashBathroomProcChance",    default = 4.0,  lists = BATHROOMS },
    { item = "Base.Mouthwash",            key = "MouthwashShopProcChance",        default = 3.0,  lists = TOILETRIES },
    { item = "Base.DentalDrill",          key = "DentalDrillProcChance",          default = 1.0,  lists = MEDICAL },
    { item = "Base.ToothFiller",          key = "ToothFillerProcChance",          default = 1.0,  lists = MEDICAL },
    { item = "Base.ToothCement",          key = "ToothCementProcChance",          default = 1.5,  lists = MEDICAL },
}

local function isBin(name)
    local n = string.lower(name)
    return n:find("bin", 1, true) or n:find("dumpster", 1, true) or n:find("garbage", 1, true)
end

local function addTo(dist, item, chance)
    if type(dist) ~= "table" or type(dist.items) ~= "table" then return end
    for i = 1, #dist.items, 2 do
        if dist.items[i] == item then return end
    end
    table.insert(dist.items, item)
    table.insert(dist.items, chance)
end

local done = false
local function addLoot()
    local list = ProceduralDistributions and ProceduralDistributions.list
    if not list or done then return end
    done = true
    for _, l in ipairs(LOOT) do
        local chance = sv(l.key, l.default)
        if chance > 0 then
            for _, name in ipairs(l.lists) do addTo(list[name], l.item, chance) end
        end
    end
    -- Toothpicks end up in any bin but a bathroom one.
    local trash = sv("ToothpickTrashProcChance", 0.6)
    if trash > 0 then
        for name, dist in pairs(list) do
            if type(name) == "string" and isBin(name) and not string.find(string.lower(name), "bathroom", 1, true) then
                addTo(dist, "Base.Toothpick", trash)
            end
        end
    end
end

Events.OnPreDistributionMerge.Add(addLoot)

-- ========================================================== spawn wear
-- Same sandbox ranges as the store-bought kind (see BYDT_Distribution.lua).
local WEAR = {
    ["Base.HomemadeToothbrush"]   = { prefix = "Toothbrush",  kind = "Cond" },
    ["Base.MakeshiftToothbrush"]  = { prefix = "Toothbrush",  kind = "Cond" },
    ["Base.HomemadeToothpaste"]   = { prefix = "Toothpaste",  kind = "Usage" },
    ["Base.MakeshiftToothpaste"]  = { prefix = "Toothpaste",  kind = "Usage" },
    ["Base.ImprovisedToothpaste"] = { prefix = "Toothpaste",  kind = "Usage" },
    ["Base.HomemadeDentalFloss"]  = { prefix = "DentalFloss", kind = "Usage" },
    ["Base.MakeshiftDentalFloss"] = { prefix = "DentalFloss", kind = "Usage" },
    ["Base.Toothpick"]            = { prefix = "Toothpick",   kind = "Cond" },
}

local DEFAULTS = { House = { 30, 90 }, Trash = { 1, 10 } }
local TOOTHPICK_DEFAULTS = { House = { 100, 100 }, Trash = { 1, 10 } }
local TRASH_CONTAINERS = { bin = true, dumpster = true, garbagebin = true, trashcan = true }
local HOUSE_ROOMS = { bathroom = true, bathroomshared = true, kitchen = true }

local function place(roomType, containerType)
    if TRASH_CONTAINERS[string.lower(containerType or "")] then return "Trash" end
    if HOUSE_ROOMS[string.lower(roomType or "")] then return "House" end
    return nil
end

local function wearFraction(spec, where)
    local defaults = (spec.prefix == "Toothpick" and TOOTHPICK_DEFAULTS or DEFAULTS)[where]
    local base = spec.prefix .. where .. spec.kind
    local lo = sv(base .. "Min", defaults[1])
    local hi = math.max(lo, sv(base .. "Max", defaults[2]))
    return (lo + ZombRand(hi - lo + 1)) / 100
end

local function onFillContainer(roomType, containerType, container)
    local where = place(roomType, containerType)
    if not where or not container then return end
    local items = container:getItems()
    for i = 0, items:size() - 1 do
        local item = items:get(i)
        local spec = WEAR[item:getFullType()]
        if spec then
            local frac = wearFraction(spec, where)
            if spec.kind == "Cond" then
                local maxCond = item:getConditionMax()
                item:setCondition(math.max(1, math.min(maxCond, math.floor(frac * maxCond + 0.5))))
            elseif item.setUsedDelta then
                item:setUsedDelta(math.max(0.01, math.min(1, frac)))
            end
        end
    end
end

Events.OnFillContainer.Add(onFillContainer)
