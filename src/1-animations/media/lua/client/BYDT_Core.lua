-- Shared helpers: hooks for upper layers, sandbox access, items and hands.
BYDT = BYDT or {}
BYDT.Core = BYDT.Core or {}

-- ============================ HOOKS ==============================
-- Upper layers react to actions without editing this layer:
--   BYDT.on("brushPerform", function(player, toothbrush, toothpaste) ... end)
-- Events: brushStart, brushPerform (player, toothbrush or nil, toothpaste or nil)
--         flossStart, flossPerform (player, floss)
--         checkStart               (player, action)  only with CHECK_TEETH_SPEAKS
--         checkPerform             (player)
--         brushOption, flossOption (player, option, label)  an available menu option
--                                  was added: upper layers may add to its tooltip
-- Mirror helpers are in BYDT.Mirror, the check-teeth queue in BYDT.CheckTeeth.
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

-- ======================= NO TEETH LEFT ===========================
-- A layer that counts teeth sets BYDT.Core.isToothless(player) and fills MOUTH_TEXTS
-- (text key -> the same text about the mouth); menus then say "Clean Mouth" and so on.
BYDT.Core.MOUTH_TEXTS = BYDT.Core.MOUTH_TEXTS or {}
function BYDT.Core.text(player, key, ...)
    local toothless = BYDT.Core.isToothless
    if player and toothless and BYDT.Core.MOUTH_TEXTS[key] and toothless(player) then
        key = BYDT.Core.MOUTH_TEXTS[key]
    end
    return getText(key, ...)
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

-- When several types are found, the highest priority is picked (default 0), so
-- an upper layer can prefer store toothpaste over homemade, and so on.
BYDT.Core.ITEM_PRIORITY = {}

-- Set to true by an upper layer whose character says what they see while checking
-- their teeth: see BYDT_CheckTeethAction:speak(). false here: a fixed duration.
BYDT.Core.CHECK_TEETH_SPEAKS = false

-- Set by an upper layer to offer brushing with a toothbrush but no toothpaste:
-- { label = context menu key, tooltip = tooltip key }. nil here: toothpaste is required.
BYDT.Core.NO_TOOTHPASTE = nil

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

-- The inventory first, then extraContainer; in each, the type with the highest
-- BYDT.Core.ITEM_PRIORITY.
local function bestIn(container, types)
    local best, bestPrio = nil, nil
    for itemType in pairs(types) do
        local item = container:getFirstTypeRecurse(itemType)
        if item then
            local prio = BYDT.Core.ITEM_PRIORITY[itemType] or 0
            if not best or prio > bestPrio then best, bestPrio = item, prio end
        end
    end
    return best
end

local function findFirst(types, player, extraContainer)
    local inv = player:getInventory()
    local item = bestIn(inv, types)
    if item then return item end
    if extraContainer and extraContainer ~= inv then
        return bestIn(extraContainer, types)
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

-- Same transfer the game itself queues (it handles corpse items specially).
local function transferAction(player, item, from, to)
    if ISInventoryTransferUtil and ISInventoryTransferUtil.newInventoryTransferAction then
        return ISInventoryTransferUtil.newInventoryTransferAction(player, item, from, to)
    end
    return ISInventoryTransferAction:new(player, item, from, to)
end

-- Where a container sits in the world, if anywhere.
local function containerSquare(container, item)
    if container:getType() == "floor" then
        local worldItem = item:getWorldItem()
        return worldItem and worldItem:getSquare()
    end
    local parent = container:getParent()
    if parent and parent.getSquare then return parent:getSquare() end
    local bag = container:getContainingItem()
    local worldItem = bag and bag:getWorldItem()
    return worldItem and worldItem:getSquare()
end

-- Queues moving an item to the main inventory before `action` starts, and remembers
-- where it came from so the action can put it back when it ends.
function BYDT.Core.queueTake(player, item, action)
    if not item then return end
    local inv = player:getInventory()
    local from = item:getContainer()
    if not from or from == inv then return end
    ISTimedActionQueue.add(transferAction(player, item, from, inv))
    action.putBack = action.putBack or {}
    table.insert(action.putBack, { item = item, container = from, square = containerSquare(from, item) })
end

-- The player may have walked away during the action (brushing allows it):
-- only put an item back if its container is still within reach, as the game requires.
local function withinReach(player, source)
    if source.container:isInCharacterInventory(player) then return true end
    local here = player:getCurrentSquare()
    local there = source.square
    if not (here and there) or here:getZ() ~= there:getZ() then return false end
    return here:DistToProper(there) < 2
end

-- Called when the action completed: queues the put-back transfers right after it.
-- Items whose container is out of reach stay in the inventory.
function BYDT.Core.queuePutBack(action)
    local player = action.character
    local inv = player:getInventory()
    local previous = action
    for _, source in ipairs(action.putBack or {}) do
        if inv:contains(source.item) and withinReach(player, source) then
            local dest = source.container
            if dest:getType() == "floor" then
                -- Dropped where the player stands, through the current floor container, like the game's Drop.
                dest = ISInventoryPage.GetFloorContainer(player:getPlayerNum())
            end
            local transfer = transferAction(player, source.item, inv, dest)
            if transfer.setAllowMissingItems then transfer:setAllowMissingItems(true) end
            ISTimedActionQueue.addAfter(previous, transfer)
            previous = transfer
        end
    end
    action.putBack = nil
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
