-- Debug menu (debug mode, or admins on a server): set the dental state of the player
-- that was clicked, yourself included, to test it.
require "BYDT_Client"

local Client = BYDT.Client

BYDT.Debug = BYDT.Debug or {}
local Debug = BYDT.Debug

local function canDebug(player)
    if getDebug() then return true end
    if not isClient() then return false end
    local ok, allowed = pcall(function() return player:getRole():hasCapability(Capability.AddItem) end)
    return ok and allowed == true
end

-- A character is drawn over the squares around the one they stand on: the player
-- nearest to a clicked square, within one square of it.
function Debug.clickedPlayer(worldobjects)
    local cell = getCell()
    local best, bestDistance
    local seen = {}
    for _, object in ipairs(worldobjects) do
        local clicked = object.getSquare and object:getSquare() or nil
        if clicked and not seen[clicked] then
            seen[clicked] = true
            for dx = -1, 1 do
                for dy = -1, 1 do
                    local sq = cell:getGridSquare(clicked:getX() + dx, clicked:getY() + dy, clicked:getZ())
                    local moving = sq and sq:getMovingObjects()
                    for i = 0, (moving and moving:size() or 0) - 1 do
                        local o = moving:get(i)
                        local distance = dx * dx + dy * dy
                        if instanceof(o, "IsoPlayer") and (not bestDistance or distance < bestDistance) then
                            best, bestDistance = o, distance
                        end
                    end
                end
            end
        end
    end
    return best
end

-- Who the server should change: an online id on a server, a local player number otherwise.
local function targetArgs(target)
    if isClient() then return { targetId = target:getOnlineID() } end
    return { targetNum = target:getPlayerNum() }
end

local function set(player, target, what, value)
    local args = targetArgs(target)
    args.what, args.value = what, value
    Client.send(player, "debug", args)
end

local function stepMenu(context, parent, label, player, target, what, values, format)
    local sub = ISContextMenu:getNew(parent)
    context:addSubMenu(parent:addOption(label), sub)
    for _, v in ipairs(values) do
        sub:addOption(format and string.format(format, v) or tostring(v), player, set, target, what, v)
    end
end

Events.OnFillWorldObjectContextMenu.Add(function(playerNum, context, worldobjects, test)
    if test then return end
    local player = getSpecificPlayer(playerNum)
    if not player or not canDebug(player) then return end
    local target = Debug.clickedPlayer(worldobjects)
    if not target then return end

    local menu = ISContextMenu:getNew(context)
    context:addSubMenu(context:addOption(getText("ContextMenu_BYDT_DebugPlayer", target:getDisplayName())), menu)
    stepMenu(context, menu, getText("ContextMenu_BYDT_SetHygiene"), player, target, "hygiene",
             { 0, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1 }, "%.1f")
    stepMenu(context, menu, getText("ContextMenu_BYDT_SetMouthState"), player, target, "mouth", { 0, 1, 2, 3, 4 })
    stepMenu(context, menu, getText("ContextMenu_BYDT_SetCavity"), player, target, "cavity", { 0, 1, 2, 3, 4 })
    stepMenu(context, menu, getText("ContextMenu_BYDT_SetInfection"), player, target, "infection", { 0, 1, 2, 3, 4 })
    stepMenu(context, menu, getText("ContextMenu_BYDT_SetPhantom"), player, target, "phantom", { 0, 1, 2, 3, 4 })
    stepMenu(context, menu, getText("ContextMenu_BYDT_SetTeethPulled"), player, target, "teeth",
             { 0, 1, 2, 5, 10, 16, 24, 31, 32 })
    menu:addOption(getText("ContextMenu_BYDT_LethalFast"), player, set, target, "lethalFast", 0)
    menu:addOption(getText("ContextMenu_BYDT_ResetFloss"), player, set, target, "resetFloss", 0)
    menu:addOption(getText("ContextMenu_BYDT_ResetBrush"), player, set, target, "resetBrush", 0)
    menu:addOption(getText("ContextMenu_BYDT_ResetCooldowns"), player, set, target, "resetCooldowns", 0)
    menu:addOption(getText("ContextMenu_BYDT_RemovePain"), player, set, target, "removePain", 0)
    menu:addOption(getText("ContextMenu_BYDT_PrintAll"), player, set, target, "print", 0)
end)
