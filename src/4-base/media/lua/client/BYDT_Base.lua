-- Full edition (client): charcoal toothpaste, floss you make, toothpicks, mouthwash
-- and filling a cavity. The client animates and shows; the server decides.
require "BYDT_Core"
require "BYDT_TeethAction"
require "BYDT_Sound"
require "BYDT_Client"
require "BYDT_Ops"
require "BYDT_BaseRules"

local Core = BYDT.Core
local Client = BYDT.Client
local Ops = BYDT.Ops
local R = BYDT.Rules
local C = BYDT.Config

-- ============================================================ item types
-- When several are carried, the best one is used.
Core.TOOTHPASTE_TYPES.ImprovisedToothpaste = true
Core.ITEM_PRIORITY.ImprovisedToothpaste = 0
Core.FLOSS_TYPES.HomemadeDentalFloss = true
Core.FLOSS_TYPES.MakeshiftDentalFloss = true

-- ============================================================ sounds
BYDT.Sound.ACTIONS.FillTooth = { sound = "BYDT_FillTooth", option = "soundFill" }
BYDT.Sound.ACTIONS.RinseMouth = { sound = "BYDT_RinseMouth", option = "soundMouthwash" }

if PZAPI and PZAPI.ModOptions then
    local options = PZAPI.ModOptions:getOptions("BYDT")
    if options then
        for _, id in ipairs({ "soundFill", "soundMouthwash" }) do
            if not options:getOption(id) then
                options:addTickBox(id, getText("UI_options_BYDT_" .. id), true,
                                   getText("UI_options_BYDT_" .. id .. "_tooltip"))
            end
        end
    end
end

-- ============================================================ filling
Ops.TOOLS.fill = { DentalDrill = true }
Ops.MENU_ITEMS.fill = { ToothFiller = true, ToothCement = true }
Ops.ORDER = { "scrape", "fill", "extract" }
Ops.ANIMS.fill = "FillTooth"
Ops.LABELS.fill = "ContextMenu_BYDT_Fill"
Ops.OTHER_LABELS.fill = "ContextMenu_BYDT_FillOther"
for itemType in pairs(C.mouthwash.items) do Ops.LIQUID_ITEMS[itemType] = true end

Ops.EXTRA_BLOCK.fill = function(player)
    local inv = player:getInventory()
    if not inv:getFirstTypeRecurse("ToothFiller") or not inv:getFirstTypeRecurse("ToothCement") then
        return "Tooltip_BYDT_Op_NeedFillItems"
    end
    return nil
end

-- ============================================================ helpers
local function now() return getGameTime():getWorldAgeHours() end

local function setTooltip(option, label, text)
    local tooltip = ISToolTip:new()
    tooltip:initialise()
    tooltip:setName(label)
    tooltip.description = text
    option.toolTip = tooltip
end

-- ============================================================ toothpick
BYDT_PickTeethAction = BYDT_TeethAction:derive("BYDT_PickTeethAction")

function BYDT_PickTeethAction:isValid()
    return self.character:getInventory():contains(self.item)
end

function BYDT_PickTeethAction:start()
    Core.saveAndClearHands(self.character, self.item)
    self:setActionAnim("PickTeeth")
    self.character:reportEvent("EventWashClothing")
end

function BYDT_PickTeethAction:perform()
    self:finish(true)
    Client.send(self.character, "pick", { item = self.item:getID() })
    ISBaseTimedAction.perform(self)
end

function BYDT_PickTeethAction:new(character, item)
    local o = BYDT_TeethAction.new(self, character, C.pick.actionTime, BYDT.sandbox("WalkingCancelsFlossing", true))
    o.item = item
    return o
end

local function onPick(player, item)
    local action = BYDT_PickTeethAction:new(player, item)
    Core.queueTake(player, item, action)
    ISTimedActionQueue.add(action)
end

-- ============================================================ mouthwash
BYDT_RinseMouthAction = BYDT_TeethAction:derive("BYDT_RinseMouthAction")

function BYDT_RinseMouthAction:isValid()
    return self.character:getInventory():contains(self.item)
end

function BYDT_RinseMouthAction:start()
    Core.saveAndClearHands(self.character, nil, self.item)
    self:setActionAnim("RinseMouth")
    self.character:reportEvent("EventWashClothing")
end

function BYDT_RinseMouthAction:perform()
    self:finish(true)
    Client.send(self.character, "mouthwash", { item = self.item:getID() })
    ISBaseTimedAction.perform(self)
end

function BYDT_RinseMouthAction:new(character, item)
    local o = BYDT_TeethAction.new(self, character, C.mouthwash.actionTime, true)
    o.item = item
    return o
end

local function onRinse(player, item)
    local action = BYDT_RinseMouthAction:new(player, item)
    Core.queueTake(player, item, action)
    ISTimedActionQueue.add(action)
end

-- What a rinse does right now: hygiene (until the day's limit) and the infection.
local function mouthwashText(player)
    local state = Client.state(player)
    local today = R.today(getGameTime())
    local copy = { mouthwashDay = state.mouthwashDay, mouthwashGainToday = state.mouthwashGainToday }
    local value = R.mouthwashValue(copy, today)
    -- Two separate effects, each on its own line: hygiene (once a day), infection (cooldown).
    local lines = { " " .. Client.valueColor(value) .. " " .. getText("Tooltip_BYDT_MouthwashHygiene", math.floor(value * 100 + 0.5)) }
    if value <= 0 then lines[#lines + 1] = " <RGB:1,1,1> " .. getText("Tooltip_BYDT_MouthwashDayFull") end
    if (state.infectionStage or 0) > 0 then
        local last = state.infectionLastMouthwash
        local hours = C.infection.mouthwashCooldownHours
        if not last or now() - last >= hours then
            lines[#lines + 1] = " " .. Client.valueColor(1) .. " " .. getText("Tooltip_BYDT_MouthwashHelps")
        else
            lines[#lines + 1] = " " .. Client.valueColor(0) .. " " .. getText("Tooltip_BYDT_MouthwashTooSoon",
                                                                           math.max(1, math.ceil(last + hours - now())))
        end
    end
    return table.concat(lines, " <LINE> ")
end

-- ============================================================ menus
local function isPick(item) return item:getType() == "Toothpick" end
local function isMouthwash(item) return C.mouthwashDef(item:getType()) ~= nil end

local function onFillInventoryMenu(playerNum, context, items)
    local player = getSpecificPlayer(playerNum)
    if not player then return end

    local pick = Core.pickItem(items, isPick)
    if pick then
        local label = getText("ContextMenu_BYDT_PickTeeth")
        local option = context:addOption(label, player, onPick, pick)
        local state = Client.state(player)
        if R.allTeethLost(state) then
            option.notAvailable = true
            setTooltip(option, label, getText("Tooltip_BYDT_NoTeethToPick"))
        else
            local value = R.pickValue(state, now())
            local text = Client.valueText(value, state.lastPickTime, C.flossRecoveryHours)
            if value > 0 then text = text .. Client.mealText(state) end
            setTooltip(option, label, text)
        end
    end

    local wash = Core.pickItem(items, isMouthwash)
    if wash then
        local label = getText("ContextMenu_BYDT_UseMouthwash")
        local option = context:addOption(label, player, onRinse, wash)
        setTooltip(option, label, mouthwashText(player))
    end
end

Events.OnFillInventoryObjectContextMenu.Add(onFillInventoryMenu)
