-- Treating a cavity: scrape it with a scalpel (early cavity) or pull the tooth with
-- pliers (any stage), on yourself or on another player who agrees. The client checks
-- and animates; the server decides.
require "BYDT_TeethAction"
require "BYDT_CheckTeeth"
require "BYDT_Sound"
require "BYDT_Client"

local Client = BYDT.Client
local R = BYDT.Rules
local C = BYDT.Config

BYDT.Ops = BYDT.Ops or {}
local Ops = BYDT.Ops

Ops.TOOLS = {
    scrape = { Scalpel = true },
    extract = { Pliers = true, MetalworkingPliers = true, ViseGrips = true },
}
Ops.ORDER = { "scrape", "extract" }
-- Other items whose right-click menu offers an operation (its tool always does).
Ops.MENU_ITEMS = Ops.MENU_ITEMS or {}
Ops.ANIMS = { scrape = "ScrapeTeeth", extract = "FlossTeeth" }
Ops.DRESSINGS = { AlcoholRippedSheets = true, AlcoholBandage = true, AlcoholedCottonBalls = true, AlcoholWipes = true }
Ops.ANTISEPTIC_KEYWORDS = {
    "alcohol", "disinfect", "whiskey", "whisky", "vodka", "rum", "gin",
    "brandy", "moonshine", "mouthwash", "antiseptic", "spirit",
}
-- Antiseptic items that aren't fluid containers (drainables), counted as liquids.
Ops.LIQUID_ITEMS = Ops.LIQUID_ITEMS or {}
-- Operations needing more than one tool: [op] = fn(player) -> tooltip key or nil.
Ops.EXTRA_BLOCK = Ops.EXTRA_BLOCK or {}
Ops.LABELS = { scrape = "ContextMenu_BYDT_Scrape", extract = "ContextMenu_BYDT_Extract" }
Ops.OTHER_LABELS = { scrape = "ContextMenu_BYDT_ScrapeOther", extract = "ContextMenu_BYDT_ExtractOther" }
Ops.LIGHT = 0.30
-- Operating on someone else: how far apart the two may stand during the operation.
Ops.PATIENT_RANGE = 2.5

BYDT.Sound.ACTIONS.ScrapeTeeth = { sound = "BYDT_ScrapeTooth", option = "soundScrape" }

if PZAPI and PZAPI.ModOptions then
    local options = PZAPI.ModOptions:getOptions("BYDT")
    if options then
        options:addTickBox("soundScrape", getText("UI_options_BYDT_soundScrape"), true,
                           getText("UI_options_BYDT_soundScrape_tooltip"))
    end
end

-- ============================================================ requirements
local function eachItem(player, fn)
    local found
    local function visit(container)
        local items = container:getItems()
        for i = 0, items:size() - 1 do
            local item = items:get(i)
            if fn(item) then found = item; return true end
            if instanceof(item, "InventoryContainer") and visit(item:getInventory()) then return true end
        end
        return false
    end
    visit(player:getInventory())
    return found
end
-- The first carried item (bags included) for which fn(item) is true.
Ops.eachItem = eachItem

function Ops.findTool(player, op)
    return eachItem(player, function(item) return Ops.TOOLS[op][item:getType()] == true end)
end

local function isAntiseptic(item)
    if Ops.LIQUID_ITEMS[item:getType()] then return true end
    local fc = item.getFluidContainer and item:getFluidContainer()
    if not fc or fc:isEmpty() or fc:getAmount() < 0.05 then return false end
    local name
    pcall(function() name = string.lower(tostring(fc:getPrimaryFluid():getFluidTypeString())) end)
    if not name then return false end
    for _, keyword in ipairs(Ops.ANTISEPTIC_KEYWORDS) do
        if string.find(name, keyword, 1, true) then return true end
    end
    return false
end

-- Same order as the server: dressings first, then liquids.
function Ops.findDisinfection(player)
    local mode = C.ops.disinfection
    if mode == "none" then return nil end
    if mode == "dressing" or mode == "any" then
        local item = eachItem(player, function(i) return Ops.DRESSINGS[i:getType()] == true end)
        if item then return item end
    end
    if mode == "liquid" or mode == "any" then
        return eachItem(player, isAntiseptic)
    end
    return nil
end

local DISINFECTION_TOOLTIPS = {
    dressing = "Tooltip_BYDT_Op_NeedSterileDressing",
    liquid = "Tooltip_BYDT_Op_NeedLiquidAntiseptic",
    any = "Tooltip_BYDT_Op_NeedDisinfectant",
}
-- [disinfection mode] = tooltip key when it's missing (an upper layer may add modes).
Ops.DISINFECTION_TOOLTIPS = DISINFECTION_TOOLTIPS

local function nameIsMirror(s)
    return type(s) == "string" and string.find(string.lower(s), "mirror", 1, true) ~= nil
end

function Ops.hasMirrorItem(player)
    return eachItem(player, function(item)
        if item:getType() == "Mirror" then return true end
        return instanceof(item, "Moveable") and nameIsMirror(item:getName())
    end) ~= nil
end

-- A wall mirror within reach, in the same room.
function Ops.findNearbyMirror(player, radius)
    local square = player:getCurrentSquare()
    if not square then return nil end
    local cell, room = getCell(), BYDT.Mirror.roomOf(square)
    local best, bestDistance
    for dx = -radius, radius do
        for dy = -radius, radius do
            local sq = cell:getGridSquare(square:getX() + dx, square:getY() + dy, square:getZ())
            if sq then
                local objects = sq:getObjects()
                for i = 0, objects:size() - 1 do
                    local obj = objects:get(i)
                    local distance = dx * dx + dy * dy
                    if (not bestDistance or distance < bestDistance) and BYDT.Mirror.isMirror(obj) then
                        local front = BYDT.Mirror.frontSquare(obj)
                        if BYDT.Mirror.roomOf(sq) == room or (front and BYDT.Mirror.roomOf(front) == room) then
                            best, bestDistance = obj, distance
                        end
                    end
                end
            end
        end
    end
    return best
end

function Ops.hasLight(player)
    local square = player:getCurrentSquare()
    if not square then return true end
    return square:getLightLevel(player:getPlayerNum()) >= Ops.LIGHT
end

-- A world mirror, the car's mirror or one carried: true plus the world mirror if any.
function Ops.mirror(player, worldMirror)
    if worldMirror then return true, worldMirror end
    local nearby = Ops.findNearbyMirror(player, C.ops.mirrorRadius)
    if nearby then return true, nearby end
    if player:getVehicle() then return true, nil end
    return Ops.hasMirrorItem(player), nil
end

-- Returns the tooltip key explaining why the operation can't be done, or nil.
function Ops.blockReason(player, op, hasMirror)
    local state = Client.state(player)
    if not R.opAllowed(state, op) then return "Tooltip_BYDT_Op_WrongStage" end
    if player:getPerkLevel(Perks.Doctor) < (C.ops.firstAidMin[op] or 0) then return "Tooltip_BYDT_Op_NeedFirstAid" end
    if not Ops.findTool(player, op) then return "Tooltip_BYDT_Op_NeedTool" end
    if C.ops.disinfection ~= "none" and not Ops.findDisinfection(player) then
        return DISINFECTION_TOOLTIPS[C.ops.disinfection] or DISINFECTION_TOOLTIPS.any
    end
    if Ops.EXTRA_BLOCK[op] then
        local reason = Ops.EXTRA_BLOCK[op](player)
        if reason then return reason end
    end
    local def = R.OPS[op]
    if def.needsMirror and C.ops.requireMirror and not hasMirror then return "Tooltip_BYDT_Op_NeedMirror" end
    if def.needsLight and not Ops.hasLight(player) then return "Tooltip_BYDT_Op_NeedLight" end
    return nil
end

-- On someone else: the surgeon's skill, tools and light count, no mirror needed. Their
-- cavity is checked by the server when asking (this client doesn't know it).
function Ops.blockReasonOther(player, op)
    if player:getPerkLevel(Perks.Doctor) < (C.ops.firstAidMin[op] or 0) then return "Tooltip_BYDT_Op_NeedFirstAid" end
    if not Ops.findTool(player, op) then return "Tooltip_BYDT_Op_NeedTool" end
    if C.ops.disinfection ~= "none" and not Ops.findDisinfection(player) then
        return DISINFECTION_TOOLTIPS[C.ops.disinfection] or DISINFECTION_TOOLTIPS.any
    end
    if Ops.EXTRA_BLOCK[op] then
        local reason = Ops.EXTRA_BLOCK[op](player)
        if reason then return reason end
    end
    if R.OPS[op].needsLight and not Ops.hasLight(player) then return "Tooltip_BYDT_Op_NeedLight" end
    return nil
end

local function near(a, b, range)
    if math.floor(a:getZ()) ~= math.floor(b:getZ()) then return false end
    local dx, dy = a:getX() - b:getX(), a:getY() - b:getY()
    return dx * dx + dy * dy <= range * range
end

-- ============================================================ timed action
BYDT_DentalOpAction = BYDT_TeethAction:derive("BYDT_DentalOpAction")

function BYDT_DentalOpAction:isValid()
    local inv = self.character:getInventory()
    if not inv:containsRecursive(self.tool) then return false end
    if self.disinfection and not inv:containsRecursive(self.disinfection) then return false end
    if self.patient then
        -- The patient must stay put, like being bandaged.
        return not self.patient:isDead() and near(self.character, self.patient, Ops.PATIENT_RANGE)
    end
    return R.opAllowed(Client.state(self.character), self.op)
end

function BYDT_DentalOpAction:start()
    BYDT.Core.saveAndClearHands(self.character, self.tool, self.disinfection)
    if self.patient then
        -- The game's own animation for treating someone else.
        self.character:faceThisObject(self.patient)
        self:setActionAnim("Loot")
        self.character:SetVariable("LootPosition", "Mid")
        return
    end
    if self.faceObject then self.character:faceThisObject(self.faceObject) end
    self:setActionAnim(Ops.ANIMS[self.op])
end

function BYDT_DentalOpAction:update()
    BYDT_TeethAction.update(self)
    if self.patient then self.character:faceThisObject(self.patient) end
end

function BYDT_DentalOpAction:perform()
    self:finish(true)
    local args = self.patient and Client.targetArgs(self.patient) or {}
    args.op = self.op
    args.tool = self.tool:getID()
    args.disinfection = self.disinfection and self.disinfection:getID() or nil
    Client.send(self.character, "op", args)
    ISBaseTimedAction.perform(self)
end

-- `patient`: another player who agreed, or nil to operate on yourself.
function BYDT_DentalOpAction:new(character, op, tool, disinfection, faceObject, patient)
    local o = BYDT_TeethAction.new(self, character, C.ops.time[op], true)
    o.op, o.tool, o.disinfection, o.faceObject, o.patient = op, tool, disinfection, faceObject, patient
    return o
end

-- Items in bags are taken out first and put back afterwards.
function Ops.queue(player, op, mirror)
    local tool = Ops.findTool(player, op)
    local disinfection = Ops.findDisinfection(player)
    local face = nil
    if mirror and R.OPS[op].needsMirror then
        face = mirror
        BYDT.Mirror.walkTo(player, mirror)
    end
    local action = BYDT_DentalOpAction:new(player, op, tool, disinfection, face)
    BYDT.Core.queueTake(player, tool, action)
    if disinfection then BYDT.Core.queueTake(player, disinfection, action) end
    ISTimedActionQueue.add(action)
end

-- The patient said yes: walk next to them and operate.
function Ops.queueOther(player, op, patient)
    local tool = Ops.findTool(player, op)
    local disinfection = C.ops.disinfection ~= "none" and Ops.findDisinfection(player) or nil
    if not tool or not patient:getCurrentSquare() then return end
    if not near(player, patient, 1.5) then luautils.walkAdj(player, patient:getCurrentSquare(), true) end
    local action = BYDT_DentalOpAction:new(player, op, tool, disinfection, nil, patient)
    BYDT.Core.queueTake(player, tool, action)
    if disinfection then BYDT.Core.queueTake(player, disinfection, action) end
    ISTimedActionQueue.add(action)
end

Client.HANDLERS.opConsent = function(player, args)
    local patient = Client.playerFrom(args)
    if patient and patient ~= player and R.OPS[args.op] then Ops.queueOther(player, args.op, patient) end
end

-- ============================================================ menus
local function setTooltip(option, label, description)
    local tooltip = ISToolTip:new()
    tooltip:initialise()
    tooltip:setName(label)
    tooltip.description = description
    option.toolTip = tooltip
end

-- Odds shown like the game's own repairs and vehicle parts: the recommended First Aid
-- level while below it, then the chance of success, from red to green. Same odds as
-- the server rolls.
local function chanceColor(chance)
    local ok, tag = pcall(function()
        local col = ColorInfo.new(1, 1, 1, 1)
        getCore():getBadHighlitedColor():interp(getCore():getGoodHighlitedColor(), chance, col)
        return "<RGB:" .. col:getR() .. "," .. col:getG() .. "," .. col:getB() .. ">"
    end)
    if ok then return tag end
    return chance >= 0.5 and "<RGB:0.6,0.9,0.6>" or "<RGB:1,0.55,0.55>"
end

function Ops.oddsText(player, op, bonus)
    if not C.ops.canFail then return nil end
    local level = player:getPerkLevel(Perks.Doctor)
    -- The level that reaches 90 % success with this bonus (none shown once reached).
    local recommended = R.recommendedFirstAid(op, bonus)
    local lines = {}
    if level < recommended then
        lines[#lines + 1] = " <BHC> " .. getText("Tooltip_vehicle_recommendedSkill", getText("IGUI_perks_Doctor"),
                                                 level .. "/" .. recommended)
    end
    local chance = R.opSuccessChance(op, level, bonus)
    lines[#lines + 1] = " " .. chanceColor(chance) .. " " .. getText("Tooltip_chanceSuccess") .. " "
                        .. math.floor(chance * 100 + 0.5) .. "%"
    return table.concat(lines, " <LINE> ")
end

local function addOption(context, player, op, hasMirror, mirror)
    local label = getText(Ops.LABELS[op])
    local reason = Ops.blockReason(player, op, hasMirror)
    if not reason then
        local option = context:addOption(label, player, Ops.queue, op, mirror)
        local odds = Ops.oddsText(player, op)
        if odds then setTooltip(option, label, odds) end
        return
    end
    local option = context:addOption(label, nil, nil)
    option.notAvailable = true
    setTooltip(option, label, getText(reason))
end

-- Operations the current cavity allows, among `ops`.
local function addOptions(context, player, ops, worldMirror)
    if (Client.state(player).cavityStage or 0) <= 0 then return end
    local hasMirror, mirror = Ops.mirror(player, worldMirror)
    for _, op in ipairs(Ops.ORDER) do
        if ops[op] and R.opAllowed(Client.state(player), op) then
            addOption(context, player, op, hasMirror, mirror)
        end
    end
end

local function onInventoryMenu(playerNum, context, items)
    local player = getSpecificPlayer(playerNum)
    if not player or (Client.state(player).cavityStage or 0) <= 0 then return end
    local ops, any = {}, false
    for _, entry in ipairs(items) do
        local item = instanceof(entry, "InventoryItem") and entry or (entry.items and entry.items[1])
        if item then
            for op, tools in pairs(Ops.TOOLS) do
                local extra = Ops.MENU_ITEMS[op]
                if tools[item:getType()] or (extra and extra[item:getType()]) then ops[op], any = true, true end
            end
        end
    end
    if any then addOptions(context, player, ops, nil) end
end

local function ask(player, patient, op)
    local args = Client.targetArgs(patient)
    args.op = op
    Client.send(player, "opAsk", args)
end

-- "Treat Bob's Teeth": only what Bob's tooth needs, once Bob agrees.
local function addOtherOptions(context, player, patient)
    local name = C.playerName(patient)
    local needed = { cavityStage = Client.cavityStageOf(patient) }
    local ops = {}
    for _, op in ipairs(Ops.ORDER) do
        if R.opAllowed(needed, op) then ops[#ops + 1] = op end
    end
    if #ops == 0 then return end
    local menu = ISContextMenu:getNew(context)
    context:addSubMenu(context:addOption(getText("ContextMenu_BYDT_TreatOther", name)), menu)
    for _, op in ipairs(ops) do
        local label = getText(Ops.OTHER_LABELS[op])
        local reason = Ops.blockReasonOther(player, op)
        if reason then
            local option = menu:addOption(label, nil, nil)
            option.notAvailable = true
            setTooltip(option, label, getText(reason))
        else
            local option = menu:addOption(label, player, ask, patient, op)
            local lines = { getText("Tooltip_BYDT_Op_AskFirst", name) }
            local odds = Ops.oddsText(player, op, C.ops.otherBonus)
            if odds then lines[#lines + 1] = odds end
            if C.ops.otherBonus > 0 then
                lines[#lines + 1] = " <RGB:1,1,1> " .. getText("Tooltip_BYDT_Op_OtherBonus", math.floor(C.ops.otherBonus * 100 + 0.5))
            end
            setTooltip(option, label, table.concat(lines, " <LINE> "))
        end
    end
end

local function onWorldMenu(playerNum, context, worldobjects, test)
    if test then return end
    local player = getSpecificPlayer(playerNum)
    if not player or player:getVehicle() then return end
    local mirror = BYDT.Mirror.find(worldobjects, player)
    if mirror then
        local all = {}
        for _, op in ipairs(Ops.ORDER) do all[op] = true end
        addOptions(context, player, all, mirror)
    end
    local patient = Client.clickedPlayer(worldobjects)
    if patient and patient ~= player and not patient:isDead() then addOtherOptions(context, player, patient) end
end

Events.OnFillInventoryObjectContextMenu.Add(onInventoryMenu)
Events.OnFillWorldObjectContextMenu.Add(onWorldMenu)
