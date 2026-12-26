-- Brush Your Damn Teeth - Traits: trait and Dentist costs from the sandbox page.
-- The game has no setter for a trait's cost, but character creation reads it from
-- Lua (getCost): only our own traits and profession answer differently.
require "BYDT_TraitsRules"

local T = BYDT.Traits

local function patchMethod(index, name, replace)
    local saved = "BYDTTraitsBase_" .. name
    if index[saved] then return end
    local base = index[name]
    if not base then return end
    index[saved] = base
    index[name] = function(self, ...)
        local ok, value = pcall(replace, self)
        if ok and value ~= nil then return value end
        return base(self, ...)
    end
end

local function classIndex(class)
    local mt = __classmetatables and class and __classmetatables[class]
    local index = mt and mt.__index
    if type(index) == "table" then return index end
end

-- The cost shown in the trait lists, as the game writes it: a good trait "-3", a bad one "+3".
local function label(cost)
    if cost == 0 then return "" end
    return (cost > 0 and "-" or "+") .. tostring(math.abs(cost))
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
    local function traitCost(def)
        local key = T.keyOf(def:getType())
        if not key then return nil end
        T.load()
        return T.cost(key)
    end
    local traits = classIndex(CharacterTraitDefinition.class)
    if traits then
        patchMethod(traits, "getCost", traitCost)
        patchMethod(traits, "getRightLabel", function(def)
            local cost = traitCost(def)
            if cost ~= nil then return label(cost) end
        end)
    end
    local professions = classIndex(CharacterProfessionDefinition.class)
    if professions then
        patchMethod(professions, "getCost", function(def)
            if not isDentist(def) then return nil end
            T.load()
            applyDentistFirstAid(def)
            -- The game counts a profession's points from Unemployed (8): Doctor is 0, Veteran -8.
            return 8 - math.floor(T.DENTIST_COST + 0.5)
        end)
    end
end)
if not ok then print("BYDT Traits: trait costs from the sandbox are not available; the scripts' costs are used.") end
