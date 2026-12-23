-- Extended loot: makeshift and homemade items in bathrooms (sandbox chances,
-- 0 = never; homemade toothpaste only by default).
if isClient() then return end

local LOOT = {
    { item = "HomemadeToothpaste",  key = "HomemadeToothpasteProcChance",  default = 0.6 },
    { item = "HomemadeToothbrush",  key = "HomemadeToothbrushProcChance",  default = 0.0 },
    { item = "MakeshiftToothpaste", key = "MakeshiftToothpasteProcChance", default = 0.0 },
    { item = "MakeshiftToothbrush", key = "MakeshiftToothbrushProcChance", default = 0.0 },
}

local function sv(key, default)
    local v = SandboxVars and SandboxVars.BYDT and SandboxVars.BYDT[key]
    if type(v) == "number" then return v end
    return default
end

local function isBin(n)
    return n:find("bin", 1, true) or n:find("dumpster", 1, true) or n:find("garbage", 1, true)
end

local done = false
local function addLoot()
    local list = ProceduralDistributions and ProceduralDistributions.list
    if not list or done then return end
    done = true
    for name, dist in pairs(list) do
        local n = string.lower(name)
        if type(dist) == "table" and type(dist.items) == "table"
           and n:find("bathroom", 1, true) and not isBin(n) then
            for _, l in ipairs(LOOT) do
                local chance = sv(l.key, l.default)
                if chance > 0 then
                    table.insert(dist.items, l.item)
                    table.insert(dist.items, chance)
                end
            end
        end
    end
end

Events.OnPreDistributionMerge.Add(addLoot)
