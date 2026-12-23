-- Brush teeth: timed action and inventory menu.
require "BYDT_TeethAction"
require "BYDT_Sound"

BYDT_BrushTeethAction = BYDT_TeethAction:derive("BYDT_BrushTeethAction")

function BYDT_BrushTeethAction:isValid()
    local inv = self.character:getInventory()
    return (self.toothpaste == nil or inv:contains(self.toothpaste))
        and (self.toothbrush == nil or inv:contains(self.toothbrush))
end

function BYDT_BrushTeethAction:start()
    BYDT.Core.saveAndClearHands(self.character, self.toothbrush, self.toothpaste)
    -- Only the toothbrush makes the brushing sound (see BYDT_Sound).
    self:setActionAnim(self.toothbrush and "BrushTeeth" or "BrushTeethFinger")

    local model = self.toothbrush and BYDT.Core.TOOTHBRUSH_HAND_MODELS[self.toothbrush:getType()]
    if model then
        self:setOverrideHandModelsString(model, nil, true)
    end

    self.character:reportEvent("EventWashClothing")
    BYDT.fire("brushStart", self.character, self.toothbrush, self.toothpaste)
end

function BYDT_BrushTeethAction:perform()
    self:finish(true)
    BYDT.fire("brushPerform", self.character, self.toothbrush, self.toothpaste)
    ISBaseTimedAction.perform(self)
end

-- toothbrush may be nil: brushing with a finger. toothpaste may be nil only when an
-- upper layer allows brushing without it (BYDT.Core.NO_TOOTHPASTE).
function BYDT_BrushTeethAction:new(character, toothbrush, toothpaste)
    local o = BYDT_TeethAction.new(self, character, BYDT.sandbox("BrushActionTime", 320),
                                  BYDT.sandbox("WalkingCancelsBrushing", false))
    o.toothbrush = toothbrush
    o.toothpaste = toothpaste
    return o
end

local function onBrush(player, toothbrush, toothpaste)
    local action = BYDT_BrushTeethAction:new(player, toothbrush, toothpaste)
    BYDT.Core.queueTake(player, toothbrush, action)
    BYDT.Core.queueTake(player, toothpaste, action)
    ISTimedActionQueue.add(action)
end

-- For upper layers that offer brushing from other items.
BYDT.Brush = { queue = onBrush }

local function setTooltip(option, label, text)
    local tooltip = ISToolTip:new()
    tooltip:initialise()
    tooltip:setName(label)
    tooltip.description = text
    option.toolTip = tooltip
end

local function onFillInventoryMenu(playerNum, context, items)
    local player = getSpecificPlayer(playerNum)
    if not player then return end

    local label = BYDT.Core.text(player, "ContextMenu_BYDT_BrushTeeth")

    local brush = BYDT.Core.pickItem(items, BYDT.Core.isToothbrush)
    if brush then
        local paste = BYDT.Core.findToothpaste(player, brush:getContainer())
        if paste then
            local option = context:addOption(label, player, onBrush, brush, paste)
            BYDT.fire("brushOption", player, option, label)
        elseif BYDT.Core.NO_TOOTHPASTE then
            local noPaste = BYDT.Core.NO_TOOTHPASTE
            local noPasteLabel = BYDT.Core.text(player, noPaste.label)
            local option = context:addOption(noPasteLabel, player, onBrush, brush, nil)
            setTooltip(option, noPasteLabel, getText(noPaste.tooltip))
            BYDT.fire("brushOption", player, option, noPasteLabel)
        else
            local option = context:addOption(label, nil, nil)
            option.notAvailable = true
            setTooltip(option, label, BYDT.Core.text(player, "Tooltip_BYDT_NeedToothpaste"))
        end
        return
    end

    local paste = BYDT.Core.pickItem(items, BYDT.Core.isToothpaste)
    if not paste then return end

    brush = BYDT.Core.findToothbrush(player, paste:getContainer())
    if brush then
        local option = context:addOption(label, player, onBrush, brush, paste)
        BYDT.fire("brushOption", player, option, label)
    else
        local fingerLabel = BYDT.Core.text(player, "ContextMenu_BYDT_BrushTeethFinger")
        local option = context:addOption(fingerLabel, player, onBrush, nil, paste)
        setTooltip(option, fingerLabel, getText("Tooltip_BYDT_NoBrushFinger"))
        BYDT.fire("brushOption", player, option, fingerLabel)
    end
end

Events.OnFillInventoryObjectContextMenu.Add(onFillInventoryMenu)
