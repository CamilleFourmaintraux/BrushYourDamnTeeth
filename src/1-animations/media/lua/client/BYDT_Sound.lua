-- Action sounds, heard by every player nearby.
-- Each client watches the animation of every character it can see and plays the
-- sound on that character's own emitter, so it is positioned like any game sound.
-- Remote characters already show our animation, so no network message is needed.
require "BYDT_ModOptions"

BYDT.Sound = BYDT.Sound or {}

-- PerformingAction value -> { sound, mod option that mutes it }. Upper layers may add to it.
BYDT.Sound.ACTIONS = BYDT.Sound.ACTIONS or {
    BrushTeeth = { sound = "BYDT_Brushing", option = "soundBrush" },
    BrushTeethFinger = { sound = "BYDT_BrushingFinger", option = "soundBrush" },
}

local playing = setmetatable({}, { __mode = "k" }) -- character -> { action, id }

local function stop(character, state)
    if character:getEmitter():isPlaying(state.id) then
        character:stopOrTriggerSound(state.id)
    end
    playing[character] = nil
end

function BYDT.Sound.updateCharacter(character)
    local action = character:getVariableString("PerformingAction")
    local entry = BYDT.Sound.ACTIONS[action]
    if entry and not BYDT.soundEnabled(entry.option) then entry = nil end

    local state = playing[character]
    if state and (state.action ~= action or not entry) then
        stop(character, state)
        state = nil
    end
    if not entry then return end

    -- The clip is shorter than the action: start it again when it ends.
    if not (state and character:getEmitter():isPlaying(state.id)) then
        -- Mod file= sound clips only resolve through playSoundLocal.
        playing[character] = { action = action, id = character:playSoundLocal(entry.sound) }
    end
end

local function eachCharacter(fn)
    local seen = {}
    if isClient() then
        local players = getOnlinePlayers()
        for i = 0, (players and players:size() or 0) - 1 do
            local p = players:get(i)
            seen[p] = true
            fn(p)
        end
    end
    for i = 0, getNumActivePlayers() - 1 do
        local p = getSpecificPlayer(i)
        if p and not seen[p] then fn(p) end
    end
end

-- A few times a second is plenty to start or stop a sound, and keeps the cost low
-- on a busy server (every visible character is looked at).
local EVERY_TICKS = 4
local ticks = 0

function BYDT.Sound.update()
    ticks = ticks + 1
    if ticks < EVERY_TICKS then return end
    ticks = 0
    eachCharacter(BYDT.Sound.updateCharacter)
    -- Characters that left the area keep no sound running.
    for character, state in pairs(playing) do
        if not character:getCurrentSquare() then stop(character, state) end
    end
end

Events.OnTick.Add(BYDT.Sound.update)
