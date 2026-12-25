-- Full edition, on the server (and in single player): mouthwash, toothpicks,
-- charcoal toothpaste and filling a cavity.
require "BYDT_Server"
require "BYDT_BaseRules"

if isClient() then return end

local S = BYDT.Server
local R = BYDT.Rules
local C = BYDT.Config

local function now() return getGameTime():getWorldAgeHours() end
local function today() return R.today(getGameTime()) end

for _, key in ipairs({ "lastPickTime", "mouthwashGainToday", "mouthwashDay", "infectionLastMouthwash" }) do
    table.insert(S.STATE_FIELDS, key)
end

S.ADVICE.cavityFill = "UI_BYDT_Advice_cavityFill"

-- Mouthwash disinfects an operation like a bottle of alcohol.
for itemType in pairs(C.mouthwash.items) do S.LIQUID_ITEMS[itemType] = true end

-- "Mouthwash only" disinfection: any of the mouthwashes, nothing else.
local baseIsDisinfection = S.isDisinfection
function S.isDisinfection(item, mode)
    if mode == "mouthwash" then return item ~= nil and C.mouthwash.items[item:getType()] ~= nil end
    return baseIsDisinfection(item, mode)
end

local function removeItem(item)
    local container = item:getContainer()
    if not container then return end
    container:Remove(item)
    if isServer() then sendRemoveItemFromContainer(container, item) end
end

-- One use of an item that wears down: `uses` uses from full condition.
local function wear(item, uses)
    local step = item:getConditionMax() / math.max(1, uses)
    local cond = math.floor(item:getCondition() - step + 0.5)
    if cond <= 0 then
        removeItem(item)
        return
    end
    item:setCondition(cond)
    if isServer() then item:syncItemFields() end
end

-- ============================================================ charcoal paste
-- Brushing with charcoal paste works, and spoils the mood a little.
local baseBrush = S.brush
function S.brush(player, args)
    local paste = S.findItem(player, args.paste)
    local improvised = paste and paste:getType() == "ImprovisedToothpaste"
    baseBrush(player, args)
    if improvised then S.addUnhappiness(player, C.improvisedUnhappiness) end
end
S.COMMANDS.brush = S.brush

-- ================================================================ toothpick
function S.pick(player, args)
    local d = S.ensure(player)
    local pick = S.findItem(player, args.item)
    if not pick or pick:getType() ~= "Toothpick" or R.toothless(d) then return end
    local value = R.pick(d, now())
    wear(pick, C.pick.uses)
    S.addXp(player, "pick", value)
    if value < S.LOW_VALUE then
        S.note(player, "UI_BYDT_Pick_NoEffect")
    else
        S.note(player, "UI_BYDT_Pick_Done")
    end
    S.pushState(player)
end

-- ================================================================ mouthwash
-- The main fluid of a bottle, if it is a spirit a character would rinse with.
function S.spiritsFluid(item)
    local fc = item and item.getFluidContainer and item:getFluidContainer()
    if not fc or fc:isEmpty() or fc:getAmount() < C.mouthwash.swig.litres - 1e-6 then return nil end
    local name
    pcall(function() name = string.lower(tostring(fc:getPrimaryFluid():getFluidTypeString())) end)
    if name and C.mouthwashSpirits[name] then return fc end
    return nil
end

-- args.item: a mouthwash, or (args.swig) a bottle of spirits.
function S.mouthwash(player, args)
    local d = S.ensure(player)
    local item = S.findItem(player, args.item)
    if not item then return end
    local def, fc = nil, nil
    if args.swig then
        fc = S.spiritsFluid(item)
        def = fc and C.mouthwash.swig
    else
        def = C.mouthwashDef(item:getType())
    end
    if not def then return end
    local gained = R.mouthwash(d, today(), def.gain)
    if fc then
        fc:adjustAmount(math.max(0, fc:getAmount() - C.mouthwash.swig.litres))
        if isServer() then item:syncItemFields() end
    else
        S.useDrainable(item, def.uses)
    end
    if (def.unhappiness or 0) > 0 then S.addUnhappiness(player, def.unhappiness) end
    local infection = R.mouthwashInfection(d, now(), def.heal)
    if infection == "effective" then
        S.note(player, "UI_BYDT_Infection_mouthwash_effective")
    elseif infection == "ineffective" then
        S.note(player, "UI_BYDT_Infection_mouthwash_ineffective")
    elseif gained > 0 then
        -- Only the store-bought kind is minty.
        S.note(player, (not fc and item:getType() == "Mouthwash") and "UI_BYDT_Mouthwash_DoneMinty" or "UI_BYDT_Mouthwash_Done")
    else
        S.note(player, "UI_BYDT_Mouthwash_NoEffect")
    end
    S.pushState(player)
end

-- ================================================================ filling
S.TOOLS.fill = { DentalDrill = true }

local function fillItems(player)
    local inv = player:getInventory()
    return inv:getFirstTypeRecurse("ToothFiller"), inv:getFirstTypeRecurse("ToothCement")
end

S.OP_EXTRA.fill = {
    blocked = function(player)
        local filler, cement = fillItems(player)
        if not filler or not cement then return "Tooltip_BYDT_Op_NeedFillItems" end
        return nil
    end,
    -- The drill (the operation's tool) and the filler wear down, the cement is used.
    use = function(player, drill)
        local filler, cement = fillItems(player)
        if drill then wear(drill, C.fill.drillUses) end
        if filler then wear(filler, C.fill.fillerUses) end
        if cement then S.useDrainable(cement, C.fill.cementUses) end
    end,
}

S.COMMANDS.pick = S.pick
S.COMMANDS.mouthwash = S.mouthwash

-- Debug menu: "Reset cooldowns" forgets the last rinse and toothpick too.
local baseDebug = S.debug
function S.debug(player, args)
    baseDebug(player, args)
    if args.what ~= "resetCooldowns" or not S.canDebug(player) then return end
    local target = player
    if args.targetId ~= nil or args.targetNum ~= nil then target = S.targetOf(args) end
    if not target then return end
    local d = S.data(target)
    d.infectionLastMouthwash, d.mouthwashGainToday, d.lastPickTime = nil, 0, nil
    S.pushState(target)
end
S.COMMANDS.debug = S.debug
