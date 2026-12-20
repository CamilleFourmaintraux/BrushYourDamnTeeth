-- Native B42 mod options. Upper layers add theirs to the same "BYDT" page.
BYDT = BYDT or {}

local OPTIONS_ID = "BYDT"

if PZAPI and PZAPI.ModOptions then
    local options = PZAPI.ModOptions:create(OPTIONS_ID, getText("UI_options_BYDT_title"))
    for _, id in ipairs({ "soundBrush" }) do
        options:addTickBox(id, getText("UI_options_BYDT_" .. id), true,
                           getText("UI_options_BYDT_" .. id .. "_tooltip"))
    end
end

-- How long what the character says stays up, per player: slow, normal, fast.
-- The option itself is added by the layer that makes the character speak.
local READING_MULT = { 1.5, 1.0, 0.7 }
function BYDT.readingTimeMult()
    if not (PZAPI and PZAPI.ModOptions) then return 1 end
    local options = PZAPI.ModOptions:getOptions(OPTIONS_ID)
    local option = options and options:getOption("readingSpeed")
    return option and READING_MULT[option:getValue()] or 1
end

function BYDT.soundEnabled(id)
    if not (PZAPI and PZAPI.ModOptions) then return true end
    local options = PZAPI.ModOptions:getOptions(OPTIONS_ID)
    local option = options and options:getOption(id)
    return option == nil or option:getValue() ~= false
end
