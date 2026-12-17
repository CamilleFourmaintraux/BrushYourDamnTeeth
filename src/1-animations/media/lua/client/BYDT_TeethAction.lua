-- Base timed action shared by brushing, flossing and checking: hands and looping sound.
require "TimedActions/ISBaseTimedAction"
require "BYDT_Core"
require "BYDT_ModOptions"

BYDT_TeethAction = ISBaseTimedAction:derive("BYDT_TeethAction")

function BYDT_TeethAction:update()
    self.character:setMetabolicTarget(Metabolics.LightDomestic)
    if self.actionSound and not (self.sound and self.character:getEmitter():isPlaying(self.sound)) then
        -- Mod file= sound clips only resolve through playSoundLocal.
        self.sound = self.character:playSoundLocal(self.actionSound)
    end
end

function BYDT_TeethAction:startSound(sound, optionId)
    if not BYDT.soundEnabled(optionId) then return end
    self.actionSound = sound
    self.sound = self.character:playSoundLocal(sound)
end

-- Ends the sound and gives the player their items back.
function BYDT_TeethAction:finish()
    self.actionSound = nil
    if self.sound and self.character:getEmitter():isPlaying(self.sound) then
        self.character:stopOrTriggerSound(self.sound)
    end
    self.sound = nil
    BYDT.Core.restoreHands(self.character)
    -- Without this the inventory keeps showing the item as equipped until clicked.
    if ISInventoryPage and ISInventoryPage.dirtyUI then
        ISInventoryPage.dirtyUI()
    end
end

function BYDT_TeethAction:stop()
    self:finish()
    ISBaseTimedAction.stop(self)
end

function BYDT_TeethAction:new(character, maxTime, stopOnWalk)
    local o = ISBaseTimedAction.new(self, character)
    o.character = character
    o.maxTime = maxTime
    o.stopOnWalk = stopOnWalk ~= false
    o.stopOnRun = true
    return o
end
