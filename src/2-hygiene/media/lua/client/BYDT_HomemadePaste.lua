-- Brushing with homemade toothpaste: baking soda, salt, charcoal or a mint leaf, so
-- brushing never depends on finding toothpaste. Water within reach is required.
require "BYDT_Brush"
require "BYDT_Client"

local C = BYDT.Config

BYDT.Homemade = BYDT.Homemade or {}
local Homemade = BYDT.Homemade

local function fluidKind(fc)
    local okW, water = pcall(function() return fc:contains(Fluid.Water) end)
    if okW and water then return "clean" end
    local okT, tainted = pcall(function() return fc:contains(Fluid.TaintedWater) end)
    if okT and tainted then return "tainted" end
    return nil
end

-- Same sources as the server, in the same order: a sink, barrel or the like next to
-- the player, then a bottle in the main inventory.
function Homemade.hasWater(player)
    local sq = player:getCurrentSquare()
    if sq then
        local cell = getCell()
        for dx = -1, 1 do
            for dy = -1, 1 do
                local s = cell:getGridSquare(sq:getX() + dx, sq:getY() + dy, sq:getZ())
                local objects = s and s:getObjects()
                for i = 0, (objects and objects:size() or 0) - 1 do
                    local o = objects:get(i)
                    local ok, usable = pcall(function()
                        if not o:hasFluid() or o:getFluidAmount() <= 0 then return false end
                        return C.allowTaintedWater or not o:isTaintedWater()
                    end)
                    if ok and usable then return true end
                end
            end
        end
    end
    local items = player:getInventory():getItems()
    for i = 0, items:size() - 1 do
        local fc = items:get(i).getFluidContainer and items:get(i):getFluidContainer()
        if fc and not fc:isEmpty() then
            local kind = fluidKind(fc)
            if kind == "clean" or (kind == "tainted" and C.allowTaintedWater) then return true end
        end
    end
    return false
end

function Homemade.isHomemade(item)
    return item ~= nil and C.substitute(item:getType()) ~= nil
end

-- Brushes this item still gives, counted as the server uses it up.
function Homemade.brushesLeft(item)
    local def = C.homemade[item:getType()]
    if not def then return 0 end
    local uses = C.homemadeUses(def)
    if instanceof(item, "DrainableComboItem") then
        local per = math.max(1, item:getMaxUses()) / uses
        local owed = item:getModData().BYDT_owed or 0
        return math.max(1, math.ceil((item:getCurrentUses() - owed) / per - 1e-6))
    end
    if instanceof(item, "Food") then
        local base = item:getBaseHunger()
        if base and base < 0 then
            return math.max(1, math.floor(item:getHungChange() / (base / uses) + 0.5))
        end
    end
    return math.max(1, uses - (item:getModData().BYDT_uses or 0))
end

local function setTooltip(option, label, description)
    local tooltip = ISToolTip:new()
    tooltip:initialise()
    tooltip:setName(label)
    tooltip.description = description
    option.toolTip = tooltip
end

local function onFillInventoryMenu(playerNum, context, items)
    local player = getSpecificPlayer(playerNum)
    if not player then return end
    local paste = BYDT.Core.pickItem(items, Homemade.isHomemade)
    if not paste then return end

    local brush = BYDT.Core.findToothbrush(player, paste:getContainer())
    local label = BYDT.Core.text(player, brush and "ContextMenu_BYDT_BrushTeeth" or "ContextMenu_BYDT_BrushTeethFinger")
    if Homemade.hasWater(player) then
        local option = context:addOption(label, player, BYDT.Brush.queue, brush, paste)
        setTooltip(option, label, getText("Tooltip_BYDT_HomemadePaste") .. " <LINE> "
            .. getText("Tooltip_BYDT_BrushesLeft", Homemade.brushesLeft(paste)))
        BYDT.fire("brushOption", player, option, label)
    else
        local option = context:addOption(label, nil, nil)
        option.notAvailable = true
        setTooltip(option, label, getText(C.allowTaintedWater and "Tooltip_BYDT_NeedWater" or "Tooltip_BYDT_NeedCleanWater"))
    end
end

Events.OnFillInventoryObjectContextMenu.Add(onFillInventoryMenu)
