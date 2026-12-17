-- Floss teeth: timed action and inventory menu.
require "BYDT_TeethAction"

BYDT_FlossTeethAction = BYDT_TeethAction:derive("BYDT_FlossTeethAction")

function BYDT_FlossTeethAction:isValid()
    return self.character:getInventory():contains(self.floss)
end

function BYDT_FlossTeethAction:start()
    BYDT.Core.saveAndClearHands(self.character, self.floss)
    self:setActionAnim("FlossTeeth")
    self:startSound("BYDT_Flossing", "soundFloss")
    self.character:reportEvent("EventWashClothing")
    BYDT.fire("flossStart", self.character, self.floss)
end

function BYDT_FlossTeethAction:perform()
    self:finish()
    BYDT.fire("flossPerform", self.character, self.floss)
    ISBaseTimedAction.perform(self)
end

function BYDT_FlossTeethAction:new(character, floss)
    local o = BYDT_TeethAction.new(self, character, BYDT.sandbox("FlossActionTime", 200),
                                  BYDT.sandbox("WalkingCancelsFlossing", true))
    o.floss = floss
    return o
end

local function onFloss(player, floss)
    local from = BYDT.Core.queueTake(player, floss)
    ISTimedActionQueue.add(BYDT_FlossTeethAction:new(player, floss))
    BYDT.Core.queueReturn(player, floss, from)
end

local function onFillInventoryMenu(playerNum, context, items)
    local player = getSpecificPlayer(playerNum)
    if not player then return end

    local floss = BYDT.Core.pickItem(items, BYDT.Core.isFloss)
    if floss then
        context:addOption(getText("ContextMenu_BYDT_FlossTeeth"), player, onFloss, floss)
    end
end

Events.OnFillInventoryObjectContextMenu.Add(onFillInventoryMenu)
