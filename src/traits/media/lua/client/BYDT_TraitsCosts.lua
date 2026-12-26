-- Brush Your Damn Teeth - Traits: trait and Dentist costs from the sandbox page.
-- The game has no setter for a trait's cost, but character creation reads it from
-- Lua (getCost): only our own traits and profession answer differently.
require "BYDT_TraitsRules"

local T = BYDT.Traits

local function patchGetCost(class, costOf)
    local mt = __classmetatables and class and __classmetatables[class]
    local index = mt and mt.__index
    if type(index) ~= "table" or index.BYDTTraitsBaseGetCost then return end
    local base = index.getCost
    if not base then return end
    index.BYDTTraitsBaseGetCost = base
    index.getCost = function(self)
        local ok, cost = pcall(costOf, self)
        if ok and cost ~= nil then return cost end
        return base(self)
    end
end

-- First Aid of the Dentist: the profession's XP boost is replaced, not added to.
local function applyDentistFirstAid(def)
    pcall(function() def:addXPBoost(Perks.Doctor, math.floor(T.DENTIST_FIRST_AID + 0.5)) end)
end

local function isDentist(def)
    local registered = BYDTTraitsRegistry and BYDTTraitsRegistry.dentistProfession
    local kind = def:getType()
    return registered ~= nil and (kind == registered or tostring(kind) == tostring(registered))
end

local ok = pcall(function()
    patchGetCost(CharacterTraitDefinition.class, function(def)
        local key = T.keyOf(def:getType())
        if not key then return nil end
        T.load()
        return T.cost(key)
    end)
    patchGetCost(CharacterProfessionDefinition.class, function(def)
        if not isDentist(def) then return nil end
        T.load()
        applyDentistFirstAid(def)
        return math.floor(T.DENTIST_POINTS + 0.5)
    end)
end)
if not ok then print("BYDT Traits: trait costs from the sandbox are not available; the scripts' costs are used.") end
