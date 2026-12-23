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

-- Runs only while messages are waiting: added to OnTick by sayInTurn, removed once
-- every queue is empty.
local ticking = false
local function showWaiting()
    local any = false
    for player, queue in pairs(waiting) do
        if player:isDead() then
            waiting[player] = nil
        elseif not haloShowing(player, queue.shownAt) then
            Client.say(player, table.remove(queue, 1))
            queue.shownAt = getTimestampMs()
            if #queue == 0 then waiting[player] = nil else any = true end
        else
            any = true
        end
    end
    if not any then
        Events.OnTick.Remove(showWaiting)
        ticking = false
    end
end

-- Shows the first message now and each next one once the previous has faded.
function Client.sayInTurn(player, messages)
    if #messages == 0 then return end
    Client.say(player, messages[1])
    if #messages == 1 then waiting[player] = nil; return end
    local queue = { shownAt = getTimestampMs() }
    for i = 2, #messages do queue[#queue + 1] = messages[i] end
    waiting[player] = queue
    if not ticking then
        ticking = true
        Events.OnTick.Add(showWaiting)
    end
end

local function text(key, arg)
    if arg ~= nil then return getText(key, arg) end
    return getText(key)
end

-- Listeners: BYDT.Client.onState(function(player, state) ... end)
local stateListeners = {}
function Client.onState(fn) table.insert(stateListeners, fn) end

local HANDLERS = {}
-- Debug "Print All" on a server: the server's numbers in this client's console too.
function HANDLERS.print(player, args)
    for _, line in ipairs(args.lines or {}) do print(line) end
end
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

-- Other files add their own server messages: BYDT.Client.HANDLERS.name = fn(player, args)
Client.HANDLERS = HANDLERS

-- Online id -> cavity stage of the other players (sent by the server when it changes).
Client.cavities = Client.cavities or {}
function HANDLERS.cavity(player, args)
    if args.id ~= nil then Client.cavities[args.id] = args.stage end
end
-- The full list (only players with a cavity): replaces what this client knew.
function HANDLERS.cavities(player, args)
    local known = {}
    for _, entry in ipairs(args.list or {}) do known[entry.id] = entry.stage end
    Client.cavities = known
end

-- Another player's cavity stage as far as this client knows (0 if unknown).
function Client.cavityStageOf(other)
    if isClient() then return Client.cavities[other:getOnlineID()] or 0 end
    -- Single player: only another local player (split screen) can be treated.
    if getSpecificPlayer(other:getPlayerNum()) ~= other then return 0 end
    return Client.state(other).cavityStage or 0
end

-- The patient is asked, like a trade request; the answer goes back to the server.
-- The window closes by itself if either of them walks away: it checks that itself,
-- a few times a second, only while it is open (nothing runs otherwise).
Client.ASK_RANGE = 3
local asking = {}

local function tooFar(a, b)
    if not a or not b or a:isDead() or b:isDead() then return true end
    if math.floor(a:getZ()) ~= math.floor(b:getZ()) then return true end
    local dx, dy = a:getX() - b:getX(), a:getY() - b:getY()
    return dx * dx + dy * dy > Client.ASK_RANGE * Client.ASK_RANGE
end

function HANDLERS.opAsk(player, args)
    local text = getText("UI_BYDT_OpAsk_" .. tostring(args.op), args.from or "?")
    local num = player:getPlayerNum()
    local function answer(_, button)
        asking[num] = nil
        Client.send(player, "opAnswer", { accept = button.internal == "YES" })
    end
    if asking[num] then asking[num]:destroy() end
    local modal = ISModalDialog:new(0, 0, 350, 150, text, true, nil, answer, num)
    modal:initialise()
    modal:addToUIManager()
    asking[num] = modal
    local surgeon, frames = Client.playerFrom(args), 0
    local baseUpdate = modal.update
    function modal:update()
        if baseUpdate then baseUpdate(self) end
        frames = frames + 1
        if frames < 15 then return end
        frames = 0
        if tooFar(player, surgeon) then
            asking[num] = nil
            self:destroy()
        end
    end
    if JoypadState and JoypadState.players[num + 1] then setJoypadFocus(num, modal) end
end

-- Who a command is about: an online id on a server, a local player number otherwise.
function Client.targetArgs(target)
    if isClient() then return { targetId = target:getOnlineID() } end
    return { targetNum = target:getPlayerNum() }
end

function Client.playerFrom(args)
    if isClient() and args.targetId ~= nil then return getPlayerByOnlineID(args.targetId) end
    if args.targetNum ~= nil then return getSpecificPlayer(args.targetNum) end
    return nil
end

-- A character is drawn over the squares around the one they stand on: the player
-- (not an animal) nearest to a clicked square, within one square of it.
function Client.clickedPlayer(worldobjects)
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
                        -- Animals are IsoPlayers too in Build 42.
                        if instanceof(o, "IsoPlayer") and not instanceof(o, "IsoAnimal")
                           and (not bestDistance or distance < bestDistance) then
                            best, bestDistance = o, distance
                        end
                    end
                end
            end
        end
    end
    return best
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
-- Nothing is blocked: the menu tooltips say how much brushing, flossing or a dose of
-- antibiotics is worth right now, so the player decides before starting. If they go
-- through with something nearly useless, the server says so at the end.
local function now() return getGameTime():getWorldAgeHours() end

-- Red to green, like the vanilla odds of success.
function Client.valueColor(value)
    local ok, tag = pcall(function()
        local col = ColorInfo.new(1, 1, 1, 1)
        getCore():getBadHighlitedColor():interp(getCore():getGoodHighlitedColor(), value, col)
        return "<RGB:" .. col:getR() .. "," .. col:getG() .. "," .. col:getB() .. ">"
    end)
    if ok then return tag end
    return value >= 0.5 and "<RGB:0.6,0.9,0.6>" or "<RGB:1,0.55,0.55>"
end

-- "Efficiency: 65%", and when it isn't full, how long until it is.
function Client.valueText(value, last, hours)
    local text = " " .. Client.valueColor(value) .. " " .. getText("Tooltip_BYDT_Efficiency",
                                                                  math.floor(value * 100 + 0.5))
    if value < 1 and last and hours > 0 and R.recovered(last, now(), hours) < 1 then
        local left = math.max(0, last + hours - now())
        if left > 0 then
            text = text .. " <LINE> <RGB:1,1,1> " .. getText("Tooltip_BYDT_FullIn", math.max(1, math.ceil(left)))
        end
    end
    return text
end

-- "Just had something to eat or drink: +50% efficiency" while the bonus lasts.
function Client.mealText(state)
    local bonus = R.mealBonus(state, now())
    if bonus <= 1 then return "" end
    return " <LINE> <RGB:1,1,1> " .. getText("Tooltip_BYDT_AfterMeal", math.floor((bonus - 1) * 100 + 0.5))
end

local function addTooltipText(option, label, text)
    if not option then return end
    if not option.toolTip then
        local tooltip = ISToolTip:new()
        tooltip:initialise()
        tooltip:setName(label)
        tooltip.description = text
        option.toolTip = tooltip
        return
    end
    local before = option.toolTip.description or ""
    option.toolTip.description = before ~= "" and (before .. " <LINE> " .. text) or text
end

BYDT.on("brushOption", function(player, option, label)
    local state = Client.state(player)
    local value = R.brushValue(state, now())
    local text = Client.valueText(value, state.lastBrushDoneTime, C.brushRecoveryHours)
    if value <= 0 and R.brushesCounted(state) >= C.rewardedBrushesPerDay - 0.005 then
        text = " " .. Client.valueColor(0) .. " " .. getText("Tooltip_BYDT_Efficiency", 0)
               .. " <LINE> <RGB:1,1,1> " .. BYDT.Core.text(player, "Tooltip_BYDT_DayFull")
    elseif value > 0 then
        text = text .. Client.mealText(state)
    end
    addTooltipText(option, label, text)
end)

BYDT.on("flossOption", function(player, option, label)
    local state = Client.state(player)
    if R.allTeethLost(state) then
        option.notAvailable = true
        addTooltipText(option, label, getText("Tooltip_BYDT_NoTeethToFloss"))
        return
    end
    local value = R.flossValue(state, now())
    local text = Client.valueText(value, state.lastFlossTime, C.flossRecoveryHours)
    if value > 0 then text = text .. Client.mealText(state) end
    addTooltipText(option, label, text)
end)

-- Antibiotics: whether a dose would help the mouth infection now. Too soon, it still
-- works as vanilla antibiotics, just not on the mouth.
local ANTIBIOTICS = { Antibiotics = true, PillsAntibiotics = true }
local function onFillInventoryMenu(playerNum, context, items)
    local player = getSpecificPlayer(playerNum)
    if not player then return end
    local state = Client.state(player)
    if (state.infectionStage or 0) <= 0 then return end
    local pill = BYDT.Core.pickItem(items, function(item) return ANTIBIOTICS[item:getType()] end)
    if not pill then return end
    local names = { pill:getCustomMenuOption(), getText("ContextMenu_Take_pills"), getText("ContextMenu_Eat") }
    for _, name in ipairs(names) do
        local option = name and context:getOptionFromName(name)
        if option then
            local last = state.infectionLastAntibiotics
            local hours = C.infection.antibioticsCooldownHours
            local ready = not last or now() - last >= hours
            local text
            if ready then
                text = " " .. Client.valueColor(1) .. " " .. getText("Tooltip_BYDT_AntibioticsHelp")
            else
                text = " " .. Client.valueColor(0) .. " " .. getText("Tooltip_BYDT_AntibioticsTooSoon")
                       .. " <LINE> <RGB:1,1,1> " .. getText("Tooltip_BYDT_AntibioticsIn",
                                                            math.max(1, math.ceil(last + hours - now())))
            end
            addTooltipText(option, name, text)
            return
        end
    end
end
Events.OnFillInventoryObjectContextMenu.Add(onFillInventoryMenu)

-- With no teeth left, menus and tooltips speak of the mouth.
function BYDT.Core.isToothless(player) return R.allTeethLost(Client.state(player)) end
local MOUTH = BYDT.Core.MOUTH_TEXTS
MOUTH.ContextMenu_BYDT_BrushTeeth = "ContextMenu_BYDT_CleanMouth"
MOUTH.ContextMenu_BYDT_BrushTeethFinger = "ContextMenu_BYDT_CleanMouthFinger"
MOUTH.ContextMenu_BYDT_BrushTeethNoPaste = "ContextMenu_BYDT_CleanMouthNoPaste"
MOUTH.ContextMenu_BYDT_CheckTeeth = "ContextMenu_BYDT_CheckMouth"
MOUTH.ContextMenu_BYDT_CheckTeethMirror = "ContextMenu_BYDT_CheckMouthMirror"
MOUTH.ContextMenu_BYDT_CheckTeethWindow = "ContextMenu_BYDT_CheckMouthWindow"
MOUTH.ContextMenu_BYDT_CheckTeethCar = "ContextMenu_BYDT_CheckMouthCar"
MOUTH.ContextMenu_BYDT_CheckTeethCarWindow = "ContextMenu_BYDT_CheckMouthCarWindow"
MOUTH.Tooltip_BYDT_NeedToothpaste = "Tooltip_BYDT_NeedToothpasteMouth"
MOUTH.Tooltip_BYDT_DayFull = "Tooltip_BYDT_DayFullMouth"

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
