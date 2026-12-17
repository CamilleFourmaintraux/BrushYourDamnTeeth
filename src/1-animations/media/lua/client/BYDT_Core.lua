-- Shared helpers: hooks for upper layers, sandbox access, items and hands.
BYDT = BYDT or {}
BYDT.Core = BYDT.Core or {}

-- ============================ HOOKS ==============================
-- Upper layers react to actions without editing this layer:
--   BYDT.on("brushPerform", function(player, toothbrush, toothpaste) ... end)
-- Events: brushStart, brushPerform (player, toothbrush or nil, toothpaste)
--         flossStart, flossPerform (player, floss)
--         checkPerform             (player)
-- "Perform" events fire once the player's hands have been restored.
local hooks = {}

function BYDT.on(event, fn)
    hooks[event] = hooks[event] or {}
    table.insert(hooks[event], fn)
end

function BYDT.fire(event, ...)
    for _, fn in ipairs(hooks[event] or {}) do
        fn(...)
    end
end

-- =========================== SANDBOX =============================
function BYDT.sandbox(key, default)
    local vars = SandboxVars and SandboxVars.BYDT
    local value = vars and vars[key]
    if value == nil then return default end
    return value
end

-- ============================ ITEMS ==============================
-- Upper layers add their own item types to these tables.
BYDT.Core.TOOTHBRUSH_TYPES = { Toothbrush = true }
BYDT.Core.TOOTHPASTE_TYPES = { Toothpaste = true }
BYDT.Core.FLOSS_TYPES      = { DentalFloss = true }

-- Toothbrush type -> model shown in hand while brushing.
BYDT.Core.TOOTHBRUSH_HAND_MODELS = { Toothbrush = "BYDT_ToothbrushHand" }

function BYDT.Core.isToothbrush(item)
    return item ~= nil and BYDT.Core.TOOTHBRUSH_TYPES[item:getType()] == true
end

function BYDT.Core.isToothpaste(item)
    return item ~= nil and BYDT.Core.TOOTHPASTE_TYPES[item:getType()] == true
end

function BYDT.Core.isFloss(item)
    return item ~= nil and BYDT.Core.FLOSS_TYPES[item:getType()] == true
end

local function findFirst(types, player, extraContainer)
    local inv = player:getInventory()
    for itemType in pairs(types) do
        local item = inv:getFirstTypeRecurse(itemType)
        if item then return item end
    end
    if extraContainer and extraContainer ~= inv then
        for itemType in pairs(types) do
            local item = extraContainer:getFirstTypeRecurse(itemType)
            if item then return item end
        end
    end
    return nil
end

function BYDT.Core.findToothbrush(player, extraContainer)
    return findFirst(BYDT.Core.TOOTHBRUSH_TYPES, player, extraContainer)
end

function BYDT.Core.findToothpaste(player, extraContainer)
    return findFirst(BYDT.Core.TOOTHPASTE_TYPES, player, extraContainer)
end

-- First item of a context menu selection (stacks or single items) matching `test`.
function BYDT.Core.pickItem(items, test)
    for _, entry in ipairs(items) do
        local item = entry
        if not instanceof(entry, "InventoryItem") then
            item = entry.items and entry.items[1] or nil
        end
        if item and test(item) then return item end
    end
    return nil
end

-- Queue moving an item to the main inventory. Returns where it came from, if it moved.
function BYDT.Core.queueTake(player, item)
    if not item then return nil end
    local inv = player:getInventory()
    local from = item:getContainer()
    if from and from ~= inv then
        ISTimedActionQueue.add(ISInventoryTransferAction:new(player, item, from, inv))
        return from
    end
    return nil
end

function BYDT.Core.queueReturn(player, item, container)
    if not (item and container) then return end
    ISTimedActionQueue.add(ISInventoryTransferAction:new(player, item, player:getInventory(), container))
end

-- ============================ HANDS ==============================
-- Kept in memory only: this layer writes nothing to the save.
local savedHands = {}

function BYDT.Core.saveAndClearHands(player, primaryItem, secondaryItem)
    local primary = player:getPrimaryHandItem()
    local secondary = player:getSecondaryHandItem()
    savedHands[player:getPlayerNum()] = { primary = primary, secondary = secondary }

    player:setPrimaryHandItem(primaryItem)
    player:setSecondaryHandItem(secondaryItem)
end

function BYDT.Core.restoreHands(player)
    local saved = savedHands[player:getPlayerNum()]
    if not saved then return end
    savedHands[player:getPlayerNum()] = nil

    local inv = player:getInventory()
    local function stillOwned(item)
        if item and inv:contains(item) then return item end
        return nil
    end
    player:setPrimaryHandItem(stillOwned(saved.primary))
    player:setSecondaryHandItem(stillOwned(saved.secondary))
end
