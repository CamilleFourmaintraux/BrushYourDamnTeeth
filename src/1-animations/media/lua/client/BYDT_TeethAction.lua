-- Base timed action shared by brushing, flossing and checking: hands and inventory.
-- Sounds are played by BYDT_Sound, which every client runs for every character.
require "TimedActions/ISBaseTimedAction"
require "BYDT_Core"

BYDT_TeethAction = ISBaseTimedAction:derive("BYDT_TeethAction")

function BYDT_TeethAction:update()
    self.character:setMetabolicTarget(Metabolics.LightDomestic)
end

-- Gives the player their items back. When the action completed, also puts back what
-- was taken from a container or the floor; a cancelled action leaves it in the inventory.
function BYDT_TeethAction:finish(completed)
    BYDT.Core.restoreHands(self.character)
    if completed then BYDT.Core.queuePutBack(self) end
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
