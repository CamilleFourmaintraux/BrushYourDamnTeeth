-- Experimental: the more teeth are missing, the longer eating takes.
-- Shared: in multiplayer the server and the eating player's client both time the
-- action, so both stretch it the same way.
require "TimedActions/ISEatFoodAction"

BYDT = BYDT or {}

local PER_TOOTH = 0.02

local function sv(key, default)
    local v = SandboxVars and SandboxVars.BYDT and SandboxVars.BYDT[key]
    if type(v) == "number" then return v end
    return default
end

-- The server keeps the dental data in the character; a multiplayer client gets a copy.
local function teethMissing(character)
    local d
    if isClient() then
        d = BYDT.Client and BYDT.Client.state(character)
    else
        local md = character:getModData()
        d = md and md.BrushYourDamnTeeth
    end
    return d and tonumber(d.teethPulled) or 0
end

-- 1 + missing teeth x 2%, capped at MissingTeethEatSlowMax, times MissingTeethEatPenalty.
function BYDT.eatSlowFactor(character)
    local missing = teethMissing(character)
    if missing <= 0 then return 1 end
    local extra = math.min(missing * PER_TOOTH, sv("MissingTeethEatSlowMax", 5.0))
    return 1 + extra * sv("MissingTeethEatPenalty", 1.0)
end

local cls = ISEatFoodAction
local ownDuration = cls and rawget(cls, "getDuration")
if type(ownDuration) == "function" and not cls.BYDT_slowed then
    cls.BYDT_slowed = true
    function cls:getDuration()
        local time = ownDuration(self)
        if type(time) ~= "number" or time <= 1 or not self.character then return time end
        local ok, factor = pcall(BYDT.eatSlowFactor, self.character)
        if ok and factor > 1 then return math.floor(time * factor + 0.5) end
        return time
    end
end
