-- Floss teeth: timed action and inventory menu.
require "BYDT_TeethAction"

BYDT_FlossTeethAction = BYDT_TeethAction:derive("BYDT_FlossTeethAction")

function BYDT_FlossTeethAction:isValid()
    return self.character:getInventory():contains(self.floss)
end

function BYDT_FlossTeethAction:start()
    BYDT.Core.saveAndClearHands(self.character, self.floss)
    self:setActionAnim("FlossTeeth")
    self.character:reportEvent("EventWashClothing")
    BYDT.fire("flossStart", self.character, self.floss)
end

function BYDT_FlossTeethAction:perform()
    self:finish(true)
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
    local action = BYDT_FlossTeethAction:new(player, floss)
    BYDT.Core.queueTake(player, floss, action)
    ISTimedActionQueue.add(action)
end

local function onFillInventoryMenu(playerNum, context, items)
    local player = getSpecificPlayer(playerNum)
    if not player then return end

    local floss = BYDT.Core.pickItem(items, BYDT.Core.isFloss)
    if floss then
        local label = getText("ContextMenu_BYDT_FlossTeeth")
        local option = context:addOption(label, player, onFloss, floss)
        BYDT.fire("flossOption", player, option, label)
    end
end

Events.OnFillInventoryObjectContextMenu.Add(onFillInventoryMenu)
