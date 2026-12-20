-- Client side of the dental state: reports finished actions to the server and keeps
-- the state it sends back, for moodles, menus and messages.
require "BYDT_Core"
require "BYDT_ModOptions"
require "BYDT_Config"
require "BYDT_Rules"

BYDT.Client = BYDT.Client or {}
local Client = BYDT.Client
local R = BYDT.Rules
local C = BYDT.Config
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

-- Per player, in the mod options: slow, normal or fast reading.
if PZAPI and PZAPI.ModOptions then
    local options = PZAPI.ModOptions:getOptions("BYDT")
    if options and not options:getOption("readingSpeed") then
        local speed = options:addComboBox("readingSpeed", getText("UI_options_BYDT_readingSpeed"),
                                          getText("UI_options_BYDT_readingSpeed_tooltip"))
        speed:addItem("UI_options_BYDT_readingSpeed_slow")
        speed:addItem("UI_options_BYDT_readingSpeed_normal", true)
        speed:addItem("UI_options_BYDT_readingSpeed_fast")
    end
end

function Client.tipDuration()
    return 400 * (BYDT.readingTimeMult and BYDT.readingTimeMult() or 1)
end

function Client.say(player, text)
    player:setHaloNote(text, 255, 255, 255, Client.tipDuration())
end

-- Messages waiting for the one above the character to disappear, per player.
local waiting = {}

local function haloShowing(player, shownAt)
    local ok, left = pcall(function() return player:getHaloTimerCount() end)
    if ok and type(left) == "number" then return left > 0 end
    -- Unknown timer: assume the note lasts its duration at 60 updates a second.
    return getTimestampMs() - shownAt < Client.tipDuration() / 60 * 1000
end

local function showWaiting()
    for player, queue in pairs(waiting) do
        if player:isDead() then
            waiting[player] = nil
        elseif not haloShowing(player, queue.shownAt) then
            Client.say(player, table.remove(queue, 1))
            queue.shownAt = getTimestampMs()
            if #queue == 0 then waiting[player] = nil end
        end
    end
end
Events.OnTick.Add(showWaiting)

-- Shows the first message now and each next one once the previous has faded.
function Client.sayInTurn(player, messages)
    if #messages == 0 then return end
    Client.say(player, messages[1])
    if #messages == 1 then waiting[player] = nil; return end
    local queue = { shownAt = getTimestampMs() }
    for i = 2, #messages do queue[#queue + 1] = messages[i] end
    waiting[player] = queue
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
-- Check Teeth actions waiting for what the server sees, per player number.
local checking = {}

-- The character says each line while checking (BYDT_CheckTeethAction:speak); if the
-- action is already over, the lines follow one another above their head.
function HANDLERS.check(player, args)
    local messages = {}
    for _, line in ipairs(args.lines or {}) do messages[#messages + 1] = text(line.key, line.arg) end
    local action = checking[player:getPlayerNum()]
    checking[player:getPlayerNum()] = nil
    if not (action and action:speak(messages)) then
        Client.sayInTurn(player, messages)
    end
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
-- Useless actions are never blocked: the player is warned when it starts and can
-- cancel it. If they go through with it, the server says it did nothing.
local function now() return getGameTime():getWorldAgeHours() end
local function today() return R.today(getGameTime()) end

BYDT.on("brushStart", function(player)
    local state = Client.state(player)
    if state.lastBrushTime and not R.canReward(state, now()) then
        Client.say(player, getText(R.allTeethLost(state) and "UI_BYDT_CleanMouth_Already" or "UI_BYDT_Brush_Already"))
    end
end)

BYDT.on("flossStart", function(player)
    local state = Client.state(player)
    if state.lastBrushTime and not R.flossHelps(state, today()) then
        Client.say(player, getText("UI_BYDT_Floss_Already"))
    end
end)

-- Antibiotics taken too soon still work as vanilla antibiotics, just not on the mouth.
local ANTIBIOTICS = { Antibiotics = true, PillsAntibiotics = true }
local function warnAntibiotics(action)
    local player, item = action.character, action.item
    if not (player and item and ANTIBIOTICS[item:getType()]) then return end
    local state = Client.state(player)
    local last = state.infectionLastAntibiotics
    if (state.infectionStage or 0) > 0 and last and now() - last < C.infection.antibioticsCooldownHours then
        Client.say(player, getText("UI_BYDT_Infection_antibiotics_warn"))
    end
end

local function hookStart(className)
    local class = _G[className]
    if not class or not class.start or class.BYDT_startHooked then return end
    local original = class.start
    class.start = function(self, ...)
        local result = original(self, ...)
        warnAntibiotics(self)
        return result
    end
    class.BYDT_startHooked = true
end
local function hookAntibiotics()
    hookStart("ISTakePillAction")
    hookStart("ISEatFoodAction")
end
hookAntibiotics()
Events.OnGameBoot.Add(hookAntibiotics)

-- Toothpaste runs out for good in this edition: a toothbrush alone still works, less well.
BYDT.Core.NO_TOOTHPASTE = {
    label = "ContextMenu_BYDT_BrushTeethNoPaste",
    tooltip = "Tooltip_BYDT_BrushNoPaste",
}

BYDT.on("brushPerform", function(player, toothbrush, toothpaste)
    if not toothpaste and not toothbrush then return end
    Client.send(player, "brush", {
        brush = toothbrush and toothbrush:getID() or nil,
        paste = toothpaste and toothpaste:getID() or nil,
    })
end)

BYDT.on("flossPerform", function(player, floss)
    if floss then Client.send(player, "floss", { floss = floss:getID() }) end
end)

-- The character speaks while checking: the server is asked as soon as it starts.
BYDT.Core.CHECK_TEETH_SPEAKS = true

BYDT.on("checkStart", function(player, action)
    checking[player:getPlayerNum()] = action
    Client.send(player, "check")
end)
