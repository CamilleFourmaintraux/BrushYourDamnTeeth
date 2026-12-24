-- The authority for dental state: runs on the server in multiplayer and in
-- single player. Clients report finished actions; everything is decided here,
-- saved in the character's modData and sent back for moodles and messages.
require "BYDT_Config"
require "BYDT_Rules"

if isClient() then return end

BYDT = BYDT or {}
BYDT.Server = BYDT.Server or {}
local S = BYDT.Server
local R = BYDT.Rules
local C = BYDT.Config

local MODULE = "BYDT"
local DATA_KEY = "BrushYourDamnTeeth"
local FULL_BODY_MASK = 0xFFFFFFFFFFF

-- ============================================================ basics
local function now() return getGameTime():getWorldAgeHours() end
local function today() return R.today(getGameTime()) end
local function rand() return ZombRand(0, 100000) / 100000 end

function S.data(player)
    local md = player:getModData()
    md[DATA_KEY] = md[DATA_KEY] or {}
    return md[DATA_KEY]
end

function S.players()
    local list = isMultiplayer() and getOnlinePlayers() or IsoPlayer.getPlayers()
    local out = {}
    if not list then return out end
    for i = 0, list:size() - 1 do
        local p = list:get(i)
        if p and not p:isDead() then out[#out + 1] = p end
    end
    return out
end

-- In single player the client handlers live in the same Lua state.
function S.send(player, command, args)
    if isServer() then
        sendServerCommand(player, MODULE, command, args or {})
    elseif BYDT.Client and BYDT.Client.receive then
        BYDT.Client.receive(player, command, args or {})
    end
end

function S.note(player, key, arg)
    S.send(player, "note", { key = key, arg = arg })
end

-- Sent to the client with every change; upper layers add their own.
S.STATE_FIELDS = S.STATE_FIELDS or {
    "dentalHygiene", "lastBrushTime", "cavityStage", "infectionStage", "phantomStage",
    "teethPulled", "hygieneTrend", "streakDisplay", "worstLevelToday", "lastFlossTime",
    "brushPointsToday", "lastBrushDoneTime", "lastMealTime", "lastChewTime", "infectionLastAntibiotics",
}

-- Every client knows every online player's cavity stage, so the menu for treating
-- someone only offers what their tooth needs. Sent when it changes (rarely).
local sharedStages = {}

local function shareCavity(player, stage)
    if not isServer() then return end -- single player: the client reads its local players
    local id = player:getOnlineID()
    if sharedStages[id] == stage then return end
    sharedStages[id] = stage
    for _, other in ipairs(S.players()) do
        if other ~= player then sendServerCommand(other, MODULE, "cavity", { id = id, stage = stage }) end
    end
end

-- Everyone's stage, as a list of the players who have a cavity.
local function cavityList()
    local list = {}
    for _, other in ipairs(S.players()) do
        local stage = S.data(other).cavityStage or 0
        if stage > 0 then list[#list + 1] = { id = other:getOnlineID(), stage = stage } end
    end
    return list
end

-- A player who just joined learns everyone's stage.
local function sendAllCavities(player)
    if not isServer() then return end
    sendServerCommand(player, MODULE, "cavities", { list = cavityList() })
end

-- Once an in-game hour, everyone gets the full list again, so a message missed while
-- someone was joining is caught up. Skipped while nobody has a cavity.
local resyncedEmpty = false
function S.resyncCavities()
    if not isServer() then return end
    local list = cavityList()
    if #list == 0 and resyncedEmpty then return end
    resyncedEmpty = #list == 0
    for _, player in ipairs(S.players()) do
        sendServerCommand(player, MODULE, "cavities", { list = list })
    end
end

function S.pushState(player)
    local d, state = S.data(player), {}
    for _, key in ipairs(S.STATE_FIELDS) do state[key] = d[key] end
    S.send(player, "state", state)
    shareCavity(player, d.cavityStage or 0)
end

-- ============================================================ stats
local statMasks = {}
local function statMask(stat)
    if statMasks[stat] then return statMasks[stat] end
    local mask
    pcall(function() mask = SyncPlayerStatsPacket.getBitMaskForStat(stat) end)
    if type(mask) ~= "number" then
        pcall(function()
            local ordered = CharacterStat.ORDERED_STATS
            for i = 0, #ordered - 1 do
                if ordered[i + 1] == stat then mask = 2 ^ i end
            end
        end)
    end
    if type(mask) ~= "number" then mask = 0xFFFFFF end
    statMasks[stat] = mask
    return mask
end

local function syncStat(player, stat)
    if isServer() then syncPlayerStats(player, statMask(stat)) end
end

local function statMax(stat)
    local ok, v = pcall(function() return stat:getMaximumValue() end)
    if ok and type(v) == "number" and v > 0 then return v end
    return 100
end

function S.addUnhappiness(player, amount)
    if amount <= 0 then return end
    player:getStats():add(CharacterStat.UNHAPPINESS, amount)
    syncStat(player, CharacterStat.UNHAPPINESS)
end

function S.unhappinessAtLeast(player, target)
    if target <= 0 then return end
    local stats = player:getStats()
    local current = stats:get(CharacterStat.UNHAPPINESS)
    if current < target then
        stats:add(CharacterStat.UNHAPPINESS, target - current)
        syncStat(player, CharacterStat.UNHAPPINESS)
    end
end

-- `fraction` of the stat's full range.
function S.addStress(player, fraction)
    if fraction <= 0 then return end
    player:getStats():add(CharacterStat.STRESS, fraction * statMax(CharacterStat.STRESS))
    syncStat(player, CharacterStat.STRESS)
end

local function headPart(player)
    return player:getBodyDamage():getBodyPart(BodyPartType.Head)
end

-- Keeps the head's extra pain at least at `pain`; returns true if it changed.
function S.headPainAtLeast(player, pain)
    if pain <= 0 then return false end
    local head = headPart(player)
    if not head or head:getAdditionalPain() >= pain then return false end
    head:setAdditionalPain(pain)
    if isServer() then syncBodyPart(head, FULL_BODY_MASK) end
    return true
end

function S.addXp(player, key, mult)
    local amount = (C.xp[key] or 0) * (mult or 1)
    if amount <= 0 then return end
    if isServer() then
        addXp(player, Perks.Doctor, amount)
    else
        player:getXp():AddXP(Perks.Doctor, amount)
    end
end

-- ============================================================ items
function S.findItem(player, id)
    if type(id) ~= "number" then return nil end
    return player:getInventory():getItemWithIDRecursiv(id)
end

local function removeItem(item)
    local container = item:getContainer()
    if not container then return end
    container:Remove(item)
    if isServer() then sendRemoveItemFromContainer(container, item) end
end

local function addItem(player, fullType)
    local inv = player:getInventory()
    local item = inv:AddItem(fullType)
    if item and isServer() then sendAddItemToContainer(inv, item) end
    return item
end

local function syncItem(item)
    if isServer() then item:syncItemFields() end
end

-- One use of a drainable, when an item gives `uses` uses. The game keeps whole doses
-- (a vanilla floss has 5, a box of baking soda 10) and rounds anything finer, so the
-- part of a dose already used is kept in modData and a dose goes once it adds up.
-- Returns true and removes the item when it runs out.
function S.useDrainable(item, uses)
    local doses = math.max(1, item:getMaxUses())
    local md = item:getModData()
    local owed = (md.BYDT_owed or 0) + doses / math.max(1, uses)
    local whole = math.floor(owed + 1e-6)
    md.BYDT_owed = math.max(0, owed - whole)
    local left = item:getCurrentUses() - whole
    if left <= 0 then
        removeItem(item)
        return true
    end
    item:setCurrentUses(left)
    syncItem(item)
    return false
end

-- Homemade toothpaste: one brush's worth of baking soda, salt, mint or charcoal.
-- Drainables lose doses, food loses food value like a spice, and anything else
-- (charcoal) counts its uses and gets lighter, so the player sees it go.
function S.useHomemade(item, uses)
    if instanceof(item, "DrainableComboItem") then return S.useDrainable(item, uses) end
    if instanceof(item, "Food") then
        local base = item:getBaseHunger()
        if base and base < 0 then
            local left = item:getHungChange() - base / uses
            if left >= base / uses / 2 then
                removeItem(item)
                return true
            end
            item:setHungChange(left)
            syncItem(item)
            return false
        end
    end
    local md = item:getModData()
    md.BYDT_uses = (md.BYDT_uses or 0) + 1
    if md.BYDT_uses >= uses then
        removeItem(item)
        return true
    end
    md.BYDT_weight = md.BYDT_weight or item:getActualWeight()
    item:setActualWeight(md.BYDT_weight * (uses - md.BYDT_uses) / uses)
    syncItem(item)
    return false
end

function S.wearToothbrush(item)
    local maxCond = item:getConditionMax()
    local step = maxCond / math.max(1, C.toothbrushDef(item:getType()).uses)
    local cond = math.floor(item:getCondition() - step + 0.5)
    if cond <= 0 then
        removeItem(item)
        return true
    end
    item:setCondition(cond)
    syncItem(item)
    return false
end

local function fluidIsWater(fc)
    local okW, water = pcall(function() return fc:contains(Fluid.Water) end)
    if okW and water then return "clean" end
    local okT, tainted = pcall(function() return fc:contains(Fluid.TaintedWater) end)
    if okT and tainted then return "tainted" end
    return nil
end

-- Sinks, barrels and the like next to the player, then bottles in the inventory.
function S.useWater(player)
    local litres = C.waterLitres
    local sq = player:getCurrentSquare()
    if sq then
        local cell, x, y, z = getCell(), sq:getX(), sq:getY(), sq:getZ()
        for dx = -1, 1 do
            for dy = -1, 1 do
                local s = cell:getGridSquare(x + dx, y + dy, z)
                local objects = s and s:getObjects()
                for i = 0, (objects and objects:size() or 0) - 1 do
                    local o = objects:get(i)
                    local ok, usable = pcall(function()
                        if not o:hasFluid() or o:getFluidAmount() <= 0 then return false end
                        return C.allowTaintedWater or not o:isTaintedWater()
                    end)
                    if ok and usable then
                        pcall(function()
                            o:useFluid(math.min(litres, o:getFluidAmount()))
                            if not instanceof(o, "IsoWorldInventoryObject") then o:transmitModData() end
                        end)
                        return true
                    end
                end
            end
        end
    end
    local items = player:getInventory():getItems()
    for i = 0, items:size() - 1 do
        local item = items:get(i)
        local fc = item.getFluidContainer and item:getFluidContainer()
        if fc and not fc:isEmpty() then
            local kind = fluidIsWater(fc)
            if kind == "clean" or (kind == "tainted" and C.allowTaintedWater) then
                -- adjustAmount() takes the new amount, not a change.
                fc:adjustAmount(math.max(0, fc:getAmount() - litres))
                syncItem(item)
                return true
            end
        end
    end
    return false
end

-- ============================================================ lifecycle
function S.ensure(player)
    local d = S.data(player)
    R.init(d, now(), today(), rand)
    R.migrate(d)
    return d
end

-- A character that was offline didn't live through that time.
function S.hello(player)
    local d, t = S.ensure(player), now()
    if d.lastSeen and t - d.lastSeen > 0.5 then R.pause(d, t - d.lastSeen) end
    d.lastSeen = t
    if isServer() then sharedStages[player:getOnlineID()] = nil end -- shared again below
    S.pushState(player)
    sendAllCavities(player)
end

-- ============================================================ actions
-- Below this, the player is told the action barely did anything (the tooltip
-- already showed it before they started).
S.LOW_VALUE = 0.25

function S.brush(player, args)
    local d = S.ensure(player)
    local t = now()
    local paste = S.findItem(player, args.paste)
    local brush = S.findItem(player, args.brush)
    -- A toothbrush alone works too, less well.
    if not paste and not brush then return end
    local homemade = paste and C.substitute(paste:getType()) or nil
    if paste and not homemade and C.homemade[paste:getType()] then return end -- substitutes off

    -- Homemade toothpaste can't be used dry: nothing happens without water.
    local hasWater = false
    if homemade then
        hasWater = S.useWater(player)
        if not hasWater then
            S.note(player, "UI_BYDT_NeedWater")
            return
        end
    end

    -- Water is a bonus with toothpaste: only used when the brush is worth something.
    local worth = R.brushValue(d, t)
    if worth > 0 and not homemade then hasWater = S.useWater(player) end
    local brushEff = brush and C.toothbrushDef(brush:getType()).efficiency or C.efficiency.finger
    local pasteEff = C.efficiency.noPaste
    if homemade then
        pasteEff = homemade.efficiency * C.homemadeEffMult
    elseif paste then
        pasteEff = C.toothpasteDef(paste:getType()).efficiency
    end
    local value = R.brush(d, t, R.effectiveness(brushEff, pasteEff, hasWater))
    S.addXp(player, "brush", value)
    if homemade then
        S.useHomemade(paste, C.homemadeUses(homemade))
        if C.substituteUnhappiness > 0 then S.addUnhappiness(player, C.substituteUnhappiness) end
    elseif paste then
        S.useDrainable(paste, C.toothpasteDef(paste:getType()).uses)
    end
    if brush then S.wearToothbrush(brush) end

    if value < S.LOW_VALUE then
        S.note(player, "UI_BYDT_NoEffect_Recent")
    end
    S.pushState(player)
end

function S.floss(player, args)
    local d = S.ensure(player)
    local floss = S.findItem(player, args.floss)
    if not floss or R.toothless(d) then return end
    local def = C.flossDef(floss:getType())
    local value = R.flossWith(d, now(), def.gain)
    S.useDrainable(floss, def.uses)
    S.addXp(player, "floss", value)
    if value < S.LOW_VALUE then
        S.note(player, "UI_BYDT_NoEffect_Recent")
    else
        S.note(player, "UI_BYDT_Floss_Done")
    end
    S.pushState(player)
end

S.ADVICE = {
    cavityScrape = "UI_BYDT_Advice_cavityScrape", cavityExtract = "UI_BYDT_Advice_cavityExtract",
    routine = "UI_BYDT_Advice_routine", keepUp = "UI_BYDT_Advice_keepUp", onTrack = "UI_BYDT_Advice_onTrack",
}

-- What the character sees, one line at a time: hygiene, the trend since yesterday,
-- missing teeth, then what to do about it. The client says them while checking.
function S.check(player)
    local d = S.ensure(player)
    local lines = {}
    local toothless = R.toothless(d)
    if toothless then
        lines[#lines + 1] = { key = "UI_BYDT_CheckMouth_" .. R.hygieneTier(d) }
    else
        lines[#lines + 1] = { key = "UI_BYDT_CheckTeeth_" .. R.hygieneTier(d) }
    end
    -- With no teeth left, everything is said of the mouth.
    local mouth = toothless and "Mouth" or ""
    if d.hygieneTrend == 1 then
        lines[#lines + 1] = { key = "UI_BYDT_Trend_better" .. mouth }
    elseif d.hygieneTrend == -1 then
        lines[#lines + 1] = { key = "UI_BYDT_Trend_worse" .. mouth }
    end
    local lost = d.teethPulled or 0
    if R.allTeethLost(d) then
        lines[#lines + 1] = { key = "UI_BYDT_MissingTeeth_all" }
    elseif lost > 0 then
        if lost == 1 then
            lines[#lines + 1] = { key = "UI_BYDT_MissingTeeth_one" }
        else
            lines[#lines + 1] = { key = "UI_BYDT_MissingTeeth_many", arg = lost }
        end
    end
    local advice = R.checkAdvice(d)
    if advice then
        local key = S.ADVICE[advice]
        if advice == "routine" and toothless then key = "UI_BYDT_Advice_routineMouth" end
        lines[#lines + 1] = { key = key }
    end
    -- Least important last: the player can stop checking once they know enough.
    if R.streakProtected(d) and R.brushesCounted(d) + 0.005 < C.brushesToAvoidDecline then
        lines[#lines + 1] = { key = "UI_BYDT_Streak_protected" }
    end
    S.send(player, "check", { lines = lines })
end

-- ============================================================ operations
S.TOOLS = {
    extract = { Pliers = true, MetalworkingPliers = true, ViseGrips = true },
    scrape = { Scalpel = true },
}
-- Sterilised rags and bandages can also be made by boiling them (vanilla recipe).
S.DRESSINGS = { AlcoholRippedSheets = true, AlcoholBandage = true, AlcoholedCottonBalls = true, AlcoholWipes = true }
local DIRTY_AFTER_USE = { AlcoholRippedSheets = "Base.RippedSheetsDirty", AlcoholBandage = "Base.BandageDirty" }
S.ANTISEPTIC_KEYWORDS = {
    "alcohol", "disinfect", "whiskey", "whisky", "vodka", "rum", "gin",
    "brandy", "moonshine", "mouthwash", "antiseptic", "spirit",
}
S.DISINFECT_LITRES = 0.05
-- Antiseptic items that aren't fluid containers (drainables), counted as liquids.
S.LIQUID_ITEMS = S.LIQUID_ITEMS or {}
-- Operations needing more than one tool: [op] = { blocked = fn(player) -> tooltip key
-- or nil, use = fn(player, tool) after the attempt }. Added by upper layers.
S.OP_EXTRA = S.OP_EXTRA or {}

local function primaryFluidName(fc)
    local name
    pcall(function()
        local fluid = fc:getPrimaryFluid()
        if fluid then name = fluid:getFluidTypeString() end
    end)
    return name and string.lower(tostring(name)) or nil
end

-- The main fluid must be an antiseptic: a drop of alcohol in water doesn't count.
function S.antisepticFluid(item)
    local fc = item and item.getFluidContainer and item:getFluidContainer()
    if not fc or fc:isEmpty() or fc:getAmount() < S.DISINFECT_LITRES then return nil end
    local name = primaryFluidName(fc)
    if not name then return nil end
    for _, keyword in ipairs(S.ANTISEPTIC_KEYWORDS) do
        if string.find(name, keyword, 1, true) then return fc end
    end
    return nil
end

function S.isDisinfection(item, mode)
    if not item then return false end
    if mode == "dressing" or mode == "any" then
        if S.DRESSINGS[item:getType()] then return true end
    end
    if mode == "liquid" or mode == "any" then
        if S.antisepticFluid(item) or S.LIQUID_ITEMS[item:getType()] then return true end
    end
    return false
end

local function useDisinfection(player, item)
    local dirty = DIRTY_AFTER_USE[item:getType()]
    if dirty then
        removeItem(item)
        addItem(player, dirty)
        return
    end
    local fc = S.antisepticFluid(item)
    if fc then
        fc:adjustAmount(math.max(0, fc:getAmount() - S.DISINFECT_LITRES))
        syncItem(item)
        return
    end
    if item.getCurrentUsesFloat and item:getCurrentUsesFloat() > 0 and item.getUseDelta then
        S.useDrainable(item, math.floor(1 / math.max(0.01, item:getUseDelta()) + 0.5))
    else
        removeItem(item)
    end
end

local function firstAid(player)
    return player:getPerkLevel(Perks.Doctor)
end

-- Why an operation can't be done right now (a tooltip key), checked on both sides.
function S.opBlocked(player, d, op, tool, disinfection)
    if not R.opAllowed(d, op) then return "Tooltip_BYDT_Op_WrongStage" end
    if firstAid(player) < (C.ops.firstAidMin[op] or 0) then return "Tooltip_BYDT_Op_NeedFirstAid" end
    if not tool or not S.TOOLS[op][tool:getType()] then return "Tooltip_BYDT_Op_NeedTool" end
    if C.ops.disinfection ~= "none" and not S.isDisinfection(disinfection, C.ops.disinfection) then
        return "Tooltip_BYDT_Op_NeedDisinfectant"
    end
    local extra = S.OP_EXTRA[op]
    if extra and extra.blocked then return extra.blocked(player) end
    return nil
end

local function opMessage(op, tier, achieved, lost)
    if op == "extract" then
        if not achieved then return tier == "critfail" and "UI_BYDT_Extract_critfail" or "UI_BYDT_Extract_fail" end
        if lost >= C.totalTeeth then return "UI_BYDT_Extract_done_all" end
        if tier == "critsuccess" then return "UI_BYDT_Extract_critsuccess" end
        if lost == 1 then return "UI_BYDT_Extract_success_one" end
        return "UI_BYDT_Extract_success_many", lost
    end
    -- "UI_BYDT_Scrape_success", "UI_BYDT_Fill_fail"...
    return "UI_BYDT_" .. string.upper(string.sub(op, 1, 1)) .. string.sub(op, 2) .. "_" .. tier
end

-- ============================================================ operating on someone else
-- Like a trade: the surgeon asks, the patient gets a yes/no window, and only then the
-- surgeon walks over and operates. The surgeon's First Aid, tools and disinfection
-- count; the patient's mouth, pain and stress take the result.
S.ASK_SECONDS = 60       -- the patient has this long to answer
S.CONSENT_SECONDS = 300  -- then the surgeon has this long to operate
S.PATIENT_RANGE = 3      -- tiles between them when asking and when operating

local asks, consents = {}, {}

-- Who a command is about: an online id on a server, a local player number otherwise.
function S.targetOf(args)
    if isServer() and args.targetId ~= nil then return getPlayerByOnlineID(args.targetId) end
    if not isServer() and args.targetNum ~= nil then return getSpecificPlayer(args.targetNum) end
    return nil
end

function S.targetArgs(player)
    if isServer() then return { targetId = player:getOnlineID() } end
    return { targetNum = player:getPlayerNum() }
end

local function playerKey(player)
    if isServer() then return player:getOnlineID() end
    return player:getPlayerNum()
end

local function closeEnough(a, b)
    if math.floor(a:getZ()) ~= math.floor(b:getZ()) then return false end
    local dx, dy = a:getX() - b:getX(), a:getY() - b:getY()
    return dx * dx + dy * dy <= S.PATIENT_RANGE * S.PATIENT_RANGE
end

function S.opAsk(surgeon, args)
    local op, patient = args.op, S.targetOf(args)
    if not R.OPS[op] or not patient or patient == surgeon or patient:isDead() then return end
    local name = C.playerName(patient)
    if not closeEnough(surgeon, patient) then return S.note(surgeon, "UI_BYDT_OpAsk_tooFar", name) end
    if not R.opAllowed(S.ensure(patient), op) then return S.note(surgeon, "UI_BYDT_OpAsk_notNeeded", name) end
    asks[playerKey(patient)] = { surgeon = playerKey(surgeon), op = op, at = getTimestampMs() }
    local request = S.targetArgs(surgeon)
    request.op, request.from = op, C.playerName(surgeon)
    S.send(patient, "opAsk", request)
    S.note(surgeon, "UI_BYDT_OpAsk_sent", name)
end

local function playerByKey(key)
    if isServer() then return getPlayerByOnlineID(key) end
    return getSpecificPlayer(key)
end

function S.opAnswer(patient, args)
    local ask = asks[playerKey(patient)]
    asks[playerKey(patient)] = nil
    if not ask or getTimestampMs() - ask.at > S.ASK_SECONDS * 1000 then return end
    local surgeon = playerByKey(ask.surgeon)
    if not surgeon or surgeon:isDead() then return end
    -- Walked away before answering: the request quietly lapses (the surgeon can't
    -- know the answer, and shouldn't go looking for them).
    if not closeEnough(surgeon, patient) then return end
    if args.accept ~= true then return S.note(surgeon, "UI_BYDT_OpAsk_declined", C.playerName(patient)) end
    consents[ask.surgeon] = { patient = playerKey(patient), op = ask.op, untilMs = getTimestampMs() + S.CONSENT_SECONDS * 1000 }
    local reply = S.targetArgs(patient)
    reply.op = ask.op
    S.send(surgeon, "opConsent", reply)
end

-- The patient the surgeon has a fresh agreement for, still close by; the agreement
-- is used up.
local function consentedPatient(surgeon, args, op)
    local consent, patient = consents[playerKey(surgeon)], S.targetOf(args)
    consents[playerKey(surgeon)] = nil
    if not consent or not patient or consent.patient ~= playerKey(patient) or consent.op ~= op
       or getTimestampMs() > consent.untilMs or patient:isDead() then
        S.note(surgeon, "UI_BYDT_OpAsk_noConsent")
        return nil
    end
    if not closeEnough(surgeon, patient) then
        S.note(surgeon, "UI_BYDT_OpAsk_tooFar", C.playerName(patient))
        return nil
    end
    return patient
end

-- On yourself, or on a patient who agreed (args.targetId / targetNum).
function S.op(player, args)
    local op = args.op
    if not R.OPS[op] then return end
    local patient, bonus = player, 0
    if args.targetId ~= nil or args.targetNum ~= nil then
        patient = consentedPatient(player, args, op)
        if not patient then return end
        bonus = C.ops.otherBonus
    end
    local d = S.ensure(patient)
    local tool = S.findItem(player, args.tool)
    local disinfection = S.findItem(player, args.disinfection)
    local blocked = S.opBlocked(player, d, op, tool, disinfection)
    if blocked then
        S.note(player, blocked)
        return
    end
    if C.ops.disinfection ~= "none" then useDisinfection(player, disinfection) end
    if S.OP_EXTRA[op] and S.OP_EXTRA[op].use then S.OP_EXTRA[op].use(player, tool) end

    local t = now()
    local result = R.opResult(op, firstAid(player), rand, bonus)
    local tier = R.opTier(result)
    local achieved, lost, stress = R.applyOp(d, op, tier, t)
    S.addStress(patient, stress)
    S.addXp(player, op, achieved and 1 or 0.4)
    if tier == "critfail" then R.critFailInfection(d, result, t, rand) end
    S.headPainAtLeast(patient, R.painTarget(d, t))

    if patient == player then
        local key, arg = opMessage(op, tier, achieved, lost)
        S.note(player, key, arg)
    else
        local outcome = op .. "_" .. tier
        S.note(patient, "UI_BYDT_Patient_" .. outcome, C.playerName(player))
        S.note(player, "UI_BYDT_Surgeon_" .. outcome, C.playerName(patient))
    end
    S.pushState(patient)
end

-- Antibiotics are eaten or taken as pills: see BYDT_ServerTicks.lua.
function S.antibiotics(player)
    local d = S.ensure(player)
    local outcome = R.antibiotics(d, now())
    if outcome == "effective" then
        S.note(player, "UI_BYDT_Infection_treat_effective")
    elseif outcome == "ineffective" then
        S.note(player, "UI_BYDT_Infection_treat_ineffective")
    end
    if outcome then S.pushState(player) end
end

-- ============================================================ debug
local DEBUG = {}
function DEBUG.hygiene(d, v) d.dentalHygiene = math.max(0, math.min(1, v)) end
function DEBUG.mouth(d, v, t) d.lastBrushTime = t - ((v > 0) and (C.mouthDays[v] * 24) or 0) end
function DEBUG.cavity(d, v, t)
    d.cavityStage, d.cavityStageTime, d.deadToothInfectTime = v, t, nil
    if v == 0 then d.cavityGraceUntil = nil end
end
function DEBUG.infection(d, v, t) R.setInfection(d, v, t) end
function DEBUG.phantom(d, v, t) R.setPhantom(d, v, t) end
-- A toggle: clicking it again ends the infection (the drain then stops).
function DEBUG.lethalFast(d, _, t)
    if d.debugFastDrain then
        R.setInfection(d, 0, t)
        d.debugFastDrain = nil
        return
    end
    if (d.infectionStage or 0) < 4 then R.setInfection(d, 4, t) end
    d.debugFastDrain = true
end
function DEBUG.teeth(d, v) d.teethPulled = math.max(0, math.min(C.totalTeeth, v)) end
function DEBUG.resetFloss(d) d.lastFlossTime = nil end
function DEBUG.resetBrush(d)
    d.brushesToday, d.brushPointsToday, d.lastBrushDoneTime = 0, 0, nil
    d.streakGameplay, d.streakDisplay, d.lastDayGood = 0, 0, nil
end
function DEBUG.resetCooldowns(d) d.infectionLastAntibiotics, d.cavityGraceUntil = nil, nil end
function DEBUG.removePain(d, _, _, player)
    d.opPainBurstPain, d.opPainBurstUntil, d.opPainSustainedPain, d.opPainSustainedUntil = nil, nil, nil, nil
    local head = headPart(player)
    head:setAdditionalPain(0)
    if isServer() then syncBodyPart(head, FULL_BODY_MASK) end
end
-- Printed in the server's log and sent to the console of whoever asked.
function DEBUG.print(d, _, _, player, sender)
    -- The server's own numbers, to compare with what a client shows.
    local ok, xp = pcall(function() return player:getXp():getXP(Perks.Doctor) end)
    local lines = { string.format("[BYDT] %s: First Aid level %s, XP %s", tostring(player:getUsername()),
        tostring(player:getPerkLevel(Perks.Doctor)), ok and tostring(xp) or "?") }
    local keys = {}
    for k in pairs(d) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do lines[#lines + 1] = string.format("[BYDT] %s = %s", k, tostring(d[k])) end
    for _, line in ipairs(lines) do print(line) end
    if isServer() and sender then S.send(sender, "print", { lines = lines }) end
end

-- Debug mode in single player, admins (who can spawn items) on a server.
function S.canDebug(player)
    if not isServer() then return getDebug() end
    local ok, allowed = pcall(function() return player:getRole():hasCapability(Capability.AddItem) end)
    return ok and allowed == true
end

-- The player the debug command is about: the clicked one, or the sender by default.
local function debugTarget(player, args)
    if args.targetId ~= nil or args.targetNum ~= nil then return S.targetOf(args) end
    return player
end

function S.debug(player, args)
    if not S.canDebug(player) then return end
    local fn = DEBUG[args.what]
    local target = debugTarget(player, args)
    if not fn or not target then return end
    fn(S.ensure(target), tonumber(args.value) or 0, now(), target, player)
    S.pushState(target)
end

-- ============================================================ commands
S.COMMANDS = {
    hello = S.hello, brush = S.brush, floss = S.floss, check = S.check, op = S.op, debug = S.debug,
    opAsk = S.opAsk, opAnswer = S.opAnswer,
}

-- Called directly in single player, through OnClientCommand on a server.
function S.receive(player, command, args)
    local fn = S.COMMANDS[command]
    if fn and player then fn(player, args or {}) end
end

Events.OnClientCommand.Add(function(module, command, player, args)
    if module == MODULE then S.receive(player, command, args) end
end)
