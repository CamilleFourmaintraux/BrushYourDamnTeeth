-- Client side of the dental state: reports finished actions to the server and keeps
-- the state it sends back, for moodles, menus and messages.
require "BYDT_Core"
require "BYDT_Config"
require "BYDT_Rules"

BYDT.Client = BYDT.Client or {}
local Client = BYDT.Client
local MODULE = "BYDT"

-- playerNum -> last state received from the server.
Client.states = Client.states or {}

function Client.state(player)
    return Client.states[player:getPlayerNum()] or {}
end

-- To the server, or straight to the server code in single player.
function Client.send(player, command, args)
    if isClient() then
        sendClientCommand(player, MODULE, command, args or {})
    elseif BYDT.Server then
        BYDT.Server.receive(player, command, args or {})
    end
end

function Client.tipDuration()
    return 400
end

function Client.say(player, text)
    player:setHaloNote(text, 255, 255, 255, Client.tipDuration())
end

local function text(key, arg)
    if arg ~= nil then return getText(key, arg) end
    return getText(key)
end

-- Listeners: BYDT.Client.onState(function(player, state) ... end)
local stateListeners = {}
function Client.onState(fn) table.insert(stateListeners, fn) end

local HANDLERS = {}
function HANDLERS.state(player, args)
    Client.states[player:getPlayerNum()] = args
    for _, fn in ipairs(stateListeners) do fn(player, args) end
end
function HANDLERS.note(player, args)
    Client.say(player, text(args.key, args.arg))
end
function HANDLERS.check(player, args)
    local parts = {}
    for _, line in ipairs(args.lines or {}) do parts[#parts + 1] = text(line.key, line.arg) end
    Client.say(player, table.concat(parts, " "))
end

function Client.receive(player, command, args)
    local fn = HANDLERS[command]
    if fn and player then fn(player, args or {}) end
end

-- A server message is for the local player whose character it was about.
Events.OnServerCommand.Add(function(module, command, args)
    if module ~= MODULE then return end
    Client.receive(getPlayer(), command, args)
end)

local function hello(playerNum, player)
    player = player or getSpecificPlayer(playerNum)
    if player then Client.send(player, "hello") end
end
Events.OnCreatePlayer.Add(hello)

-- ============================================================ actions
BYDT.on("brushPerform", function(player, toothbrush, toothpaste)
    if not toothpaste then return end
    Client.send(player, "brush", {
        brush = toothbrush and toothbrush:getID() or nil,
        paste = toothpaste:getID(),
    })
end)

BYDT.on("flossPerform", function(player, floss)
    if floss then Client.send(player, "floss", { floss = floss:getID() }) end
end)

BYDT.on("checkPerform", function(player)
    Client.send(player, "check")
end)
