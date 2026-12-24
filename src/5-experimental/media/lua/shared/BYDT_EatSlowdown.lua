-- Experimental: missing teeth make chewing harder.
--  * Eating slows down with each tooth lost, up to twice as long once the character
--    counts as toothless (sandbox ToothlessPercent, half the teeth by default).
--  * Past that, they can no longer chew: only soft food (soup, stew, mash, yoghurt,
--    jam, ice cream...) and drinks. Smoking and drinking are never slowed.
-- Shared: in multiplayer the server and the eating player's client both time and
-- check the action, so both decide the same way.
require "TimedActions/ISEatFoodAction"
require "BYDT_Rules"

BYDT = BYDT or {}
local R = BYDT.Rules

local function sv(key, default)
    local v = SandboxVars and SandboxVars.BYDT and SandboxVars.BYDT[key]
    if v == nil then return default end
    return v
end

-- The server keeps the dental data in the character; a multiplayer client gets a copy.
local function dentalData(character)
    if isClient() then
        return BYDT.Client and BYDT.Client.state(character) or {}
    end
    local md = character:getModData()
    return md and md.BrushYourDamnTeeth or {}
end

-- Eat types and name parts of food that needs no chewing. Other mods can add theirs.
BYDT.SOFT_EAT_TYPES = BYDT.SOFT_EAT_TYPES or {
    pot = true, ["2handbowl"] = true, bucket = true, teacup = true,
    candrink = true, popcan = true, glugfood = true,
}
BYDT.SOFT_NAMES = BYDT.SOFT_NAMES or {
    "soup", "stew", "broth", "porridge", "oatmeal", "yoghurt", "yogurt", "icecream", "creamocle",
    "jam", "marmalade", "honey", "pudding", "mash", "smashed", "puree", "compote", "applesauce",
    "babyfood", "custard", "gravy", "syrup", "sauce", "ketchup", "mustard", "mayonnaise",
    "peanutbutter", "butter", "dip_", "milk", "sourcream", "paste", "juice", "smoothie",
}
-- Things that sound soft but are chewed.
BYDT.CHEWED_NAMES = BYDT.CHEWED_NAMES or {
    "cookie", "doughnut", "jellybean", "jellyroll", "sandwich", "butterchunker", "dough",
}

local function call(item, method)
    local ok, value = pcall(function() return item[method](item) end)
    if ok then return value end
    return nil
end

local function smokedOrDrunk(item)
    local ok, smokable = pcall(function() return item:hasTag(ItemTag.SMOKABLE) end)
    if ok and smokable then return true end
    if call(item, "getCustomMenuOption") == getText("ContextMenu_Drink") then return true end
    return string.lower(tostring(call(item, "getEatType") or "")) == "popcan"
end

-- Whether eating this needs teeth.
function BYDT.needsChewing(item)
    if not item or smokedOrDrunk(item) then return false end
    if BYDT.SOFT_EAT_TYPES[string.lower(tostring(call(item, "getEatType") or ""))] then return false end
    local name = string.lower(tostring(call(item, "getType") or ""))
    for _, part in ipairs(BYDT.CHEWED_NAMES) do
        if string.find(name, part, 1, true) then return true end
    end
    for _, part in ipairs(BYDT.SOFT_NAMES) do
        if string.find(name, part, 1, true) then return false end
    end
    return true
end

-- How much longer chewing takes: 1 with every tooth, 1 + MissingTeethEatPenalty (2x by
-- default) once toothless, in a straight line in between.
function BYDT.eatSlowFactor(character)
    local d = dentalData(character)
    local share = R.teethLostShare(d)
    if share <= 0 then return 1 end
    local limit = math.max(0.01, BYDT.Config.toothlessPercent / 100)
    return 1 + math.min(1, share / limit) * math.max(0, tonumber(sv("MissingTeethEatPenalty", 1.0)) or 1)
end

-- Toothless characters can't chew at all (sandbox MissingTeethNoSolidFood).
function BYDT.cannotChew(character, item)
    if sv("MissingTeethNoSolidFood", true) == false then return false end
    return R.toothless(dentalData(character)) and BYDT.needsChewing(item)
end

local cls = ISEatFoodAction
if cls and not cls.BYDT_chewing then
    cls.BYDT_chewing = true

    local ownDuration = rawget(cls, "getDuration")
    if type(ownDuration) == "function" then
        function cls:getDuration()
            local time = ownDuration(self)
            if type(time) ~= "number" or time <= 1 or not self.character then return time end
            local ok, slow = pcall(function()
                return BYDT.needsChewing(self.item) and BYDT.eatSlowFactor(self.character) or 1
            end)
            if ok and slow > 1 then return math.floor(time * slow + 0.5) end
            return time
        end
    end

    -- Whatever starts the eating (menu, hotbar, another mod): solid food is refused.
    local ownValidStart = rawget(cls, "isValidStart")
    if type(ownValidStart) == "function" then
        function cls:isValidStart()
            local ok, refuse = pcall(BYDT.cannotChew, self.character, self.item)
            if ok and refuse then
                if not isServer() and self.character.Say then
                    self.character:Say(getText("UI_BYDT_CannotChew"))
                end
                return false
            end
            return ownValidStart(self)
        end
    end
end
