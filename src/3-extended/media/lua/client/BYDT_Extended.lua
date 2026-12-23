-- Extended (client): the new toothbrushes and toothpastes work with every
-- dental action, and fur can be collected from animals.
require "BYDT_Core"

local Core = BYDT.Core

-- Brush menus and item lookups (layer 1). When several are carried, the best
-- one is used: store-bought, then homemade, then makeshift.
Core.TOOTHBRUSH_TYPES.HomemadeToothbrush = true
Core.TOOTHBRUSH_TYPES.MakeshiftToothbrush = true
Core.TOOTHPASTE_TYPES.HomemadeToothpaste = true
Core.TOOTHPASTE_TYPES.MakeshiftToothpaste = true
Core.ITEM_PRIORITY.Toothbrush = 3
Core.ITEM_PRIORITY.HomemadeToothbrush = 2
Core.ITEM_PRIORITY.MakeshiftToothbrush = 1
Core.ITEM_PRIORITY.Toothpaste = 3
Core.ITEM_PRIORITY.HomemadeToothpaste = 2
Core.ITEM_PRIORITY.MakeshiftToothpaste = 1
Core.TOOTHBRUSH_HAND_MODELS.HomemadeToothbrush = "BYDT_MakeshiftToothbrushHand"
Core.TOOTHBRUSH_HAND_MODELS.MakeshiftToothbrush = "BYDT_MakeshiftToothbrushHand"

-- ============================================================ collect fur
local function onCollectFur(animal, player)
    pcall(function()
        local vec = animal:getAttachmentWorldPos("head")
        if vec then
            vec:set(vec:x(), vec:y(), animal:getZ())
            ISTimedActionQueue.add(ISWalkToTimedActionF:new(player, vec))
        end
    end)
    ISTimedActionQueue.add(BYDT_CollectFurAction:new(player, animal))
end

-- The submenu vanilla made for this animal (named after it).
local function animalSubMenu(context, animal)
    local name = animal:getFullName()
    for _, opt in ipairs(context.options) do
        if opt.name == name and opt.subOption then
            return context:getSubMenu(opt.subOption)
        end
    end
    return nil
end

local function addCollectFur(playerNum, context, animal)
    if not animal or not BYDT.Config.furFor(animal) then return end
    local player = getSpecificPlayer(playerNum)
    local menu = player and animalSubMenu(context, animal)
    if not menu then return end

    local label = getText("ContextMenu_BYDT_CollectFur")
    local option = menu:addOption(label, animal, onCollectFur, player)
    option.iconTexture = getTexture("media/ui/BYDT_collect_fur.png")
    local tooltip = ISWorldObjectContextMenu.addToolTip()
    tooltip:setName(label)
    tooltip.description = getText("Tooltip_BYDT_CollectFur")
    option.toolTip = tooltip
end

if AnimalContextMenu and AnimalContextMenu.doMenu and not AnimalContextMenu.BYDT_wrapped then
    AnimalContextMenu.BYDT_wrapped = true
    local original = AnimalContextMenu.doMenu
    AnimalContextMenu.doMenu = function(player, context, animal, test)
        original(player, context, animal, test)
        if not test then pcall(addCollectFur, player, context, animal) end
    end
end

-- TEMPORARY diagnostic (remove before release): the weights the game loaded.
Events.OnGameStart.Add(function()
    for _, t in ipairs({ "MakeshiftToothbrush", "HomemadeToothbrush", "MakeshiftToothpaste", "HomemadeToothpaste", "Toothbrush" }) do
        pcall(function()
            local s = getScriptManager():getItem("Base." .. t)
            local it = instanceItem("Base." .. t)
            print("[BYDT] weight " .. t .. ": script=" .. tostring(s and s:getActualWeight())
                .. " item=" .. tostring(it and it:getUnequippedWeight()))
        end)
    end
end)
