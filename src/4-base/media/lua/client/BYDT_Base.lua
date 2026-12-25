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

-- "Mouthwash only" disinfection, as on the server.
Ops.DISINFECTION_TOOLTIPS.mouthwash = "Tooltip_BYDT_Op_NeedMouthwash"
local baseFindDisinfection = Ops.findDisinfection
function Ops.findDisinfection(player)
    if C.ops.disinfection == "mouthwash" then
        return Ops.eachItem(player, function(item) return C.mouthwash.items[item:getType()] ~= nil end)
    end
    return baseFindDisinfection(player)
end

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

-- A swig of spirits is held in the main hand, like a drink.
local function spiritsFluid(item)
    local fc = item and item.getFluidContainer and item:getFluidContainer()
    if not fc or fc:isEmpty() or fc:getAmount() < C.mouthwash.swig.litres - 1e-6 then return nil end
    local name
    pcall(function() name = string.lower(tostring(fc:getPrimaryFluid():getFluidTypeString())) end)
    return name and C.mouthwashSpirits[name] and name or nil
end

function BYDT_RinseMouthAction:start()
    Core.saveAndClearHands(self.character, nil, self.item)
    self:setActionAnim("RinseMouth")
    self.character:reportEvent("EventWashClothing")
end

function BYDT_RinseMouthAction:perform()
    self:finish(true)
    Client.send(self.character, "mouthwash", { item = self.item:getID(), swig = self.swig })
    ISBaseTimedAction.perform(self)
end

function BYDT_RinseMouthAction:new(character, item, swig)
    local o = BYDT_TeethAction.new(self, character, C.mouthwash.actionTime, true)
    o.item = item
    o.swig = swig == true
    return o
end

local function onRinse(player, item, swig)
    local action = BYDT_RinseMouthAction:new(player, item, swig)
    Core.queueTake(player, item, action)
    ISTimedActionQueue.add(action)
end

-- What a rinse does right now: hygiene (until the day's limit) and the infection.
local function mouthwashText(player, def)
    local state = Client.state(player)
    local today = R.today(getGameTime())
    local copy = { mouthwashDay = state.mouthwashDay, mouthwashGainToday = state.mouthwashGainToday }
    local value = R.mouthwashValue(copy, today)
    -- Two separate effects, each on its own line: hygiene (once a day), infection (cooldown).
    local lines = { " " .. Client.valueColor(value) .. " " .. getText("Tooltip_BYDT_MouthwashHygiene", math.floor(value * 100 + 0.5)) }
    if value <= 0 then lines[#lines + 1] = " <RGB:1,1,1> " .. getText("Tooltip_BYDT_MouthwashDayFull") end
    if (def.unhappiness or 0) > 0 then
        local color = def.unhappiness >= 10 and Client.valueColor(0) or Client.valueColor(0.5)
        lines[#lines + 1] = " " .. color .. " " .. getText("Tooltip_BYDT_CausesUnhappiness")
    end
    if (state.infectionStage or 0) > 0 then
        local last = state.infectionLastMouthwash
        local hours = C.infection.mouthwashCooldownHours
        if not last or now() - last >= hours then
            local key = (def.heal or 1) < 1 and "Tooltip_BYDT_MouthwashHelpsLittle" or "Tooltip_BYDT_MouthwashHelps"
            lines[#lines + 1] = " " .. Client.valueColor(def.heal or 1) .. " " .. getText(key)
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
        if R.toothless(state) then
            option.notAvailable = true
            setTooltip(option, label, getText("Tooltip_BYDT_NoTeethToPick"))
        else
            -- Worth it once after each meal that was chewed, within a few hours.
            local value = R.pickValue(state, now())
            local text = " " .. Client.valueColor(value) .. " " .. getText("Tooltip_BYDT_Efficiency", math.floor(value * 100 + 0.5))
            local key = R.pickAfterMeal(state, now()) and "Tooltip_BYDT_PickAfterMeal" or "Tooltip_BYDT_PickNoMeal"
            text = text .. " <LINE> <RGB:1,1,1> " .. getText(key, math.floor(C.pick.mealHours + 0.5))
            setTooltip(option, label, text)
        end
    end

    local wash = Core.pickItem(items, isMouthwash)
    if wash then
        local label = getText("ContextMenu_BYDT_UseMouthwash")
        local option = context:addOption(label, player, onRinse, wash, false)
        setTooltip(option, label, mouthwashText(player, C.mouthwashDef(wash:getType())))
    end

    -- No mouthwash at all: a swig of spirits, spat out.
    local bottle = Core.pickItem(items, function(item) return spiritsFluid(item) ~= nil end)
    if bottle then
        local label = getText("ContextMenu_BYDT_RinseWithSpirits")
        local option = context:addOption(label, player, onRinse, bottle, true)
        setTooltip(option, label, mouthwashText(player, C.mouthwash.swig))
    end
end

Events.OnFillInventoryObjectContextMenu.Add(onFillInventoryMenu)
