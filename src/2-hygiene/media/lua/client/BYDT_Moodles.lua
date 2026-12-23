-- MoodleFramework moodles: mouth state, cavity, mouth infection, phantom pain.
require "MF_ISMoodle"
require "BYDT_Client"

local Client = BYDT.Client
local R = BYDT.Rules
local C = BYDT.Config

local MOODLES = {
    mouth = { name = "BYDT_MouthState", picture = "media/ui/BYDT_mouth_state.png" },
    cavity = { name = "BYDT_Cavity", picture = "media/ui/BYDT_cavity.png" },
    infection = { name = "BYDT_MouthInfection", picture = "media/ui/BYDT_mouth_infection.png" },
    phantom = { name = "BYDT_PhantomPain", picture = "media/ui/BYDT_phantom_pain.png" },
}

for _, m in pairs(MOODLES) do MF.createMoodle(m.name) end

local SIMPLE = { "mild", "moderate", "severe", "lethal" }
local CLINICAL = { "gingivitis", "periodontitis", "abscess", "sepsis" }

-- Bad levels 1 to 4 sit at values 0.75, 0.5, 0.25 and 0.
local function valueForLevel(level)
    level = math.max(0, math.min(4, level or 0))
    if level == 0 then return 1.0 end
    return (4 - level) / 4
end

-- Moodles set up for a character with no teeth left (their mouth-state texts differ).
local setUpToothless = {}

local function titles(player, which, level)
    if which == "mouth" then
        local mouth = R.allTeethLost(Client.state(player)) and "Mouth" or ""
        return getText("Moodles_BYDT_lvl" .. level .. mouth), getText("Moodles_BYDT_desc_lvl" .. level .. mouth)
    elseif which == "cavity" then
        return getText("Moodles_BYDT_Cavity_lvl" .. level), getText("Moodles_BYDT_Cavity_desc_lvl" .. level)
    elseif which == "infection" then
        local clinical = player:getPerkLevel(Perks.Doctor) >= C.infection.clinicalNamesFirstAid
        local name = (clinical and CLINICAL or SIMPLE)[level]
        return getText("Moodles_BYDT_MouthInfection_" .. name), getText("Moodles_BYDT_MouthInfection_desc_lvl" .. level)
    end
    return getText("Moodles_BYDT_PhantomPain_lvl" .. level), getText("Moodles_BYDT_PhantomPain_desc_lvl" .. level)
end

local function setup(player)
    setUpToothless[player:getPlayerNum()] = R.allTeethLost(Client.state(player))
    for which, m in pairs(MOODLES) do
        local moodle = MF.getMoodle(m.name, player:getPlayerNum())
        if moodle then
            moodle:setThresholds(valueForLevel(4), valueForLevel(3), valueForLevel(2), valueForLevel(1),
                                 nil, nil, nil, nil)
            local picture = getTexture(m.picture)
            for level = 1, 4 do
                local title, description = titles(player, which, level)
                moodle:setTitle(2, level, title)
                moodle:setDescription(2, level, description)
                if picture then moodle:setPicture(2, level, picture) end
            end
        end
    end
end

local function levels(player)
    local state = Client.state(player)
    local mouth = 0
    if state.lastBrushTime then mouth = R.mouthLevel(state, getGameTime():getWorldAgeHours()) end
    return {
        mouth = mouth,
        cavity = state.cavityStage or 0,
        infection = state.infectionStage or 0,
        phantom = state.phantomStage or 0,
    }
end

local function update(player)
    if not player then return end
    if setUpToothless[player:getPlayerNum()] ~= R.allTeethLost(Client.state(player)) then setup(player) end
    local current = levels(player)
    for which, m in pairs(MOODLES) do
        local moodle = MF.getMoodle(m.name, player:getPlayerNum())
        if moodle then moodle:setValue(valueForLevel(current[which])) end
    end
end

local function eachLocalPlayer(fn)
    for i = 0, getNumActivePlayers() - 1 do
        local player = getSpecificPlayer(i)
        if player and not player:isDead() then fn(player) end
    end
end

Events.OnCreatePlayer.Add(function(playerNum, player)
    player = player or getSpecificPlayer(playerNum)
    if not player then return end
    setup(player)
    update(player)
end)

-- Clinical names appear once First Aid is high enough.
Events.LevelPerk.Add(function(player, perk)
    if perk == Perks.Doctor and player:isLocalPlayer() then setup(player) end
end)

Events.EveryTenMinutes.Add(function() eachLocalPlayer(update) end)
Client.onState(update)
