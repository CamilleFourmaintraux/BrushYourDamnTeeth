-- Experimental: a toothless character's "Eat" option is greyed out for solid food,
-- with the reason (the action itself also refuses it: see BYDT_EatSlowdown.lua).
require "BYDT_EatSlowdown"
require "BYDT_Client"

local function onFillInventoryMenu(playerNum, context, items)
    local player = getSpecificPlayer(playerNum)
    if not player then return end
    local food = BYDT.Core.pickItem(items, function(item) return instanceof(item, "Food") end)
    if not food or not BYDT.cannotChew(player, food) then return end
    for _, name in ipairs({ getText("ContextMenu_Eat"), getText("ContextMenu_OpenAndEat") }) do
        local option = name and context:getOptionFromName(name)
        if option then
            option.notAvailable = true
            option.subOption = nil
            local tooltip = ISToolTip:new()
            tooltip:initialise()
            tooltip:setName(name)
            tooltip.description = getText("Tooltip_BYDT_CannotChew")
            option.toolTip = tooltip
        end
    end
end

Events.OnFillInventoryObjectContextMenu.Add(onFillInventoryMenu)
