-- Loot: how often dental items spawn, and how worn they are when found.
if isClient() then return end

local function sv(key, default)
    local v = SandboxVars and SandboxVars.BYDT and SandboxVars.BYDT[key]
    if type(v) == "number" then return v end
    return default
end

-- ======================================================== spawn chances
-- Public: an edition with more uses for an item can add its own line.
BYDT = BYDT or {}
BYDT.LOOT_MULTIPLIERS = BYDT.LOOT_MULTIPLIERS or {}
local MULTIPLIERS = BYDT.LOOT_MULTIPLIERS
for _, m in ipairs({
    { item = "Mirror",      key = "MirrorProcMultiplier",      default = 1.0 },
    { item = "Toothbrush",  key = "ToothbrushProcMultiplier",  default = 1.5 },
    { item = "Toothpaste",  key = "ToothpasteProcMultiplier",  default = 2.0 },
    { item = "DentalFloss", key = "DentalFlossProcMultiplier", default = 1.0 },
}) do table.insert(MULTIPLIERS, m) end

-- Found in bathroom bins only; other bins keep whatever vanilla gives them.
local TRASH = {
    { item = "Toothbrush",  key = "ToothbrushTrashProcChance",  default = 0.5 },
    { item = "Toothpaste",  key = "ToothpasteTrashProcChance",  default = 0.5 },
    { item = "DentalFloss", key = "DentalFlossTrashProcChance", default = 0.4 },
}

local function isBin(name)
    local n = string.lower(name)
    return n:find("bin", 1, true) or n:find("dumpster", 1, true) or n:find("garbage", 1, true)
end

local function matches(entry, itemType)
    return entry == itemType or entry == "Base." .. itemType
end

local function scale(items, itemType, mult)
    if type(items) ~= "table" then return end
    for i = 1, #items - 1, 2 do
        if matches(items[i], itemType) and type(items[i + 1]) == "number" then
            items[i + 1] = items[i + 1] * mult
        end
    end
end

-- Sets the chance where the item is listed, adding it to bathroom bins.
local function setTrashChance(items, itemType, chance, add)
    if type(items) ~= "table" then return end
    for i = 1, #items - 1, 2 do
        if matches(items[i], itemType) then
            items[i + 1] = chance
            return
        end
    end
    if add and chance > 0 then
        table.insert(items, itemType)
        table.insert(items, chance)
    end
end

local adjusted = false
local function adjustLoot()
    local list = ProceduralDistributions and ProceduralDistributions.list
    if not list or adjusted then return end
    adjusted = true
    for name, dist in pairs(list) do
        if type(dist) == "table" then
            if isBin(name) then
                local bathroom = string.find(string.lower(name), "bathroom", 1, true) ~= nil
                for _, t in ipairs(TRASH) do
                    setTrashChance(dist.items, t.item, sv(t.key, t.default), bathroom)
                    if type(dist.junk) == "table" then
                        setTrashChance(dist.junk.items, t.item, sv(t.key, t.default), false)
                    end
                end
            else
                for _, m in ipairs(MULTIPLIERS) do
                    local mult = sv(m.key, m.default)
                    if mult ~= 1 then
                        scale(dist.items, m.item, mult)
                        if type(dist.junk) == "table" then scale(dist.junk.items, m.item, mult) end
                    end
                end
            end
        end
    end
end

Events.OnPreDistributionMerge.Add(adjustLoot)

-- ========================================================== spawn wear
local WEAR = {
    ["Base.Toothbrush"]  = { prefix = "Toothbrush",  kind = "Cond" },
    ["Base.Toothpaste"]  = { prefix = "Toothpaste",  kind = "Usage" },
    ["Base.DentalFloss"] = { prefix = "DentalFloss", kind = "Usage" },
}

local DEFAULTS = { House = { 30, 90 }, Trash = { 1, 10 } }
local TRASH_CONTAINERS = { bin = true, dumpster = true, garbagebin = true, trashcan = true }
local HOUSE_ROOMS = { bathroom = true, bathroomshared = true, kitchen = true }

local function place(roomType, containerType)
    if TRASH_CONTAINERS[string.lower(containerType or "")] then return "Trash" end
    if HOUSE_ROOMS[string.lower(roomType or "")] then return "House" end
    return nil
end

local function wearFraction(spec, where)
    local base = spec.prefix .. where .. spec.kind
    local lo = sv(base .. "Min", DEFAULTS[where][1])
    local hi = math.max(lo, sv(base .. "Max", DEFAULTS[where][2]))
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
