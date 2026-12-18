-- Debug menu (debug mode, or admins on a server): set the dental state to test it.
require "BYDT_Client"

local Client = BYDT.Client

local function canDebug(player)
    if getDebug() then return true end
    if not isClient() then return false end
    local ok, allowed = pcall(function() return player:getRole():hasCapability(Capability.AddItem) end)
    return ok and allowed == true
end

local function set(player, what, value)
    Client.send(player, "debug", { what = what, value = value })
end

local function stepMenu(context, parent, label, player, what, values, format)
    local sub = ISContextMenu:getNew(context)
    context:addSubMenu(parent:addOption(label), sub)
    for _, v in ipairs(values) do
        sub:addOption(format and string.format(format, v) or tostring(v), player, set, what, v)
    end
end

Events.OnFillWorldObjectContextMenu.Add(function(playerNum, context, worldobjects, test)
    if test then return end
    local player = getSpecificPlayer(playerNum)
    if not player or not canDebug(player) then return end

    local menu = ISContextMenu:getNew(context)
    context:addSubMenu(context:addOption(getText("ContextMenu_BYDT_Debug")), menu)
    stepMenu(context, menu, getText("ContextMenu_BYDT_SetHygiene"), player, "hygiene",
             { 0, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1 }, "%.1f")
    stepMenu(context, menu, getText("ContextMenu_BYDT_SetMouthState"), player, "mouth", { 0, 1, 2, 3, 4 })
    stepMenu(context, menu, getText("ContextMenu_BYDT_SetCavity"), player, "cavity", { 0, 1, 2, 3, 4 })
    stepMenu(context, menu, getText("ContextMenu_BYDT_SetInfection"), player, "infection", { 0, 1, 2, 3, 4 })
    stepMenu(context, menu, getText("ContextMenu_BYDT_SetPhantom"), player, "phantom", { 0, 1, 2, 3, 4 })
    stepMenu(context, menu, getText("ContextMenu_BYDT_SetTeethPulled"), player, "teeth", { 0, 1, 2, 5, 10, 16, 24, 31, 32 })
    menu:addOption(getText("ContextMenu_BYDT_ResetFloss"), player, set, "resetFloss", 0)
    menu:addOption(getText("ContextMenu_BYDT_ResetBrush"), player, set, "resetBrush", 0)
    menu:addOption(getText("ContextMenu_BYDT_ResetCooldowns"), player, set, "resetCooldowns", 0)
    menu:addOption(getText("ContextMenu_BYDT_RemovePain"), player, set, "removePain", 0)
    menu:addOption(getText("ContextMenu_BYDT_PrintAll"), player, set, "print", 0)
end)
