-- Check teeth: timed action, mirrors, car and window reflections.
require "BYDT_TeethAction"

BYDT_CheckTeethAction = BYDT_TeethAction:derive("BYDT_CheckTeethAction")

function BYDT_CheckTeethAction:isValid()
    return self.mirrorItem == nil or self.character:getInventory():contains(self.mirrorItem)
end

-- ============================== SPEECH ==============================
-- An upper layer can make the character say what they see while checking
-- (BYDT.Core.CHECK_TEETH_SPEAKS = true). The action then waits for the words:
-- speak() is called with the messages, the action lasts exactly as long as it takes
-- to say them all (at least the sandbox duration), and nothing is left to read after.
local SPEECH_WAIT_MS = 3000         -- no answer by then: fall back to the sandbox duration
local SPEECH_HALO_TIME = 10000      -- each message stays up until the next one replaces it

-- Time to say one message, in action time: a short pause plus time to read it.
-- Time to read a line, scaled by the player's reading speed (mod options).
function BYDT_CheckTeethAction.speechTime(text)
    local mult = BYDT.readingTimeMult and BYDT.readingTimeMult() or 1
    return (70 + 3 * string.len(text or "")) * mult
end

local function sayNow(character, text)
    character:setHaloNote(text, 255, 255, 255, SPEECH_HALO_TIME)
end

-- Returns false when the action is already over (the caller shows the messages itself).
function BYDT_CheckTeethAction:speak(messages)
    if self.over or not self.action then return false end
    if #messages == 0 then return true end
    local ends, total = {}, 0
    for i, text in ipairs(messages) do
        total = total + BYDT_CheckTeethAction.speechTime(text)
        ends[i] = total
    end
    local minimum = BYDT.sandbox("CheckTeethActionTime", 160)
    if total < minimum then
        -- Spread the extra time over the messages.
        for i = 1, #ends do ends[i] = ends[i] * minimum / total end
        total = minimum
    end
    for i = 1, #ends do ends[i] = ends[i] / total end
    self.speech = { messages = messages, ends = ends, shown = 0 }
    self.maxTime = total
    if self.action then self.action:setTime(total) end
    self:updateSpeech()
    return true
end

function BYDT_CheckTeethAction:updateSpeech()
    local speech = self.speech
    if not speech then return end
    local delta = self.maxTime > 0 and self:getJobDelta() or 0
    local index = #speech.messages
    for i, finish in ipairs(speech.ends) do
        if delta < finish then index = i; break end
    end
    if index ~= speech.shown then
        speech.shown = index
        sayNow(self.character, speech.messages[index])
    end
end

-- The last words disappear with the action: there is nothing left to wait for.
function BYDT_CheckTeethAction:endSpeech()
    self.over = true
    if self.speech then
        -- The game ignores a display time of 0 (the old one would keep an empty
        -- box over the head): a tiny time lets the note go on the next tick.
        self.character:setHaloNote("", 255, 255, 255, 0.01)
        self.speech = nil
    end
end

function BYDT_CheckTeethAction:update()
    BYDT_TeethAction.update(self)
    if self.speech then
        self:updateSpeech()
    elseif self.maxTime == -1 and getTimestampMs() - (self.speechAskedAt or 0) > SPEECH_WAIT_MS then
        self.maxTime = BYDT.sandbox("CheckTeethActionTime", 160)
        self.action:setTime(self.maxTime)
    end
end

function BYDT_CheckTeethAction:stop()
    self:endSpeech()
    BYDT_TeethAction.stop(self)
end

function BYDT_CheckTeethAction:start()
    BYDT.Core.saveAndClearHands(self.character, self.mirrorItem)

    if self.faceObject then
        self.character:faceThisObject(self.faceObject)
    end

    if self.mirrorItem then
        self:setActionAnim("CheckTeethWithMirror")
        self:setOverrideHandModelsString("BYDT_MirrorHand", nil, true)
    else
        self:setActionAnim("CheckTeeth")
    end

    if BYDT.Core.CHECK_TEETH_SPEAKS then
        self.speechAskedAt = getTimestampMs()
        BYDT.fire("checkStart", self.character, self)
    end
end

function BYDT_CheckTeethAction:perform()
    self:endSpeech()
    self:finish(true)
    BYDT.fire("checkPerform", self.character)
    ISBaseTimedAction.perform(self)
end

function BYDT_CheckTeethAction:new(character, mirrorItem, faceObject)
    -- When the character speaks, the length is only known once the words are (see speak()).
    local time = BYDT.Core.CHECK_TEETH_SPEAKS and -1 or BYDT.sandbox("CheckTeethActionTime", 160)
    local o = BYDT_TeethAction.new(self, character, time, BYDT.sandbox("WalkingCancelsCheckTeeth", true))
    o.mirrorItem = mirrorItem
    o.faceObject = faceObject
    return o
end

local function checkLabel(suffix, player)
    return BYDT.Core.text(player, "ContextMenu_BYDT_CheckTeeth" .. suffix)
end

local function queueCheckTeeth(player, mirrorItem, faceObject)
    local action = BYDT_CheckTeethAction:new(player, mirrorItem, faceObject)
    BYDT.Core.queueTake(player, mirrorItem, action)
    ISTimedActionQueue.add(action)
end

local function nameLooksLikeMirror(s)
    if type(s) ~= "string" then return false end
    return string.find(string.lower(s), "mirror", 1, true) ~= nil
end

-- Picked-up mirrors are generic Moveables: match by type or name, not sprite.
local function isMirrorInventoryItem(item)

    if not item then
        return false
    end

    if item:getType() == "Mirror" then
        return true
    end

    if instanceof(item, "Moveable") then
        if item.getCustomName and nameLooksLikeMirror(item:getCustomName()) then
            return true
        end
        if item.getName and nameLooksLikeMirror(item:getName()) then
            return true
        end
        if item.getWorldSprite and nameLooksLikeMirror(item:getWorldSprite()) then
            return true
        end
    end

    return false
end

local function onFillInventoryMenu(playerNum, context, items)
    local player = getSpecificPlayer(playerNum)
    if not player then return end

    local mirror = BYDT.Core.pickItem(items, isMirrorInventoryItem)
    if mirror then
        context:addOption(checkLabel("", player), player, queueCheckTeeth, mirror)
    end
end

Events.OnFillInventoryObjectContextMenu.Add(onFillInventoryMenu)

local function spriteIsMirror(sprite)
    if not sprite then
        return false
    end

    local props = sprite:getProperties()
    if not props then
        return false
    end

    if props:has("IsMirror") then
        return true
    end

    if props:has("CustomName") and props:get("CustomName") == "Mirror" then
        return true
    end

    return false
end

-- The tall wall mirror, facing east (01_8) or south (01_9). Its tile has no IsMirror
-- property, it is drawn over the squares in front of it, and it is looked into from
-- its own square. Every other mirror keeps the general rules below.
local TALL_MIRRORS = {
    walls_decoration_01_8 = "E",
    walls_decoration_01_9 = "S",
}

local function tallMirrorFacing(obj)
    if not obj then return nil end
    local sprite = obj.getSprite and obj:getSprite() or nil
    local name = sprite and sprite.getName and sprite:getName() or nil
    if name and TALL_MIRRORS[name] then return TALL_MIRRORS[name] end
    local attached = obj.getAttachedAnimSprite and obj:getAttachedAnimSprite() or nil
    if attached then
        for n = 0, attached:size() - 1 do
            local spr = attached:get(n)
            local parent = spr and spr:getParentSprite() or nil
            local parentName = parent and parent:getName() or nil
            if parentName and TALL_MIRRORS[parentName] then return TALL_MIRRORS[parentName] end
        end
    end
    return nil
end

-- Wall mirrors aren't in worldobjects: they hang as attached walls_decoration sprites.
local function objectIsMirror(obj)
    if not obj then
        return false
    end

    if tallMirrorFacing(obj) then
        return true
    end

    if obj.getSprite and spriteIsMirror(obj:getSprite()) then
        return true
    end

    if obj.getAttachedAnimSprite then
        local attached = obj:getAttachedAnimSprite()
        if attached then
            for n = 1, attached:size() do
                local spr = attached:get(n - 1)
                local parent = spr and spr:getParentSprite() or nil
                if parent and parent:getName()
                    and luautils.stringStarts(parent:getName(), "walls_decoration")
                    and spriteIsMirror(parent)
                then
                    return true
                end
            end
        end
    end

    return false
end

local function mirrorFrontSquare(mirror)
    local square = mirror.getSquare and mirror:getSquare() or nil
    if not square then
        return nil
    end

    if tallMirrorFacing(mirror) then
        return square
    end

    local sprite = mirror:getSprite()
    local props = sprite and sprite:getProperties() or nil

    if props and props:has("Facing") then
        local facing = props:get("Facing")
        if facing == "S" then return square:getS()
        elseif facing == "N" then return square:getN()
        elseif facing == "E" then return square:getE()
        elseif facing == "W" then return square:getW() end
    end
    return nil
end

local function roomOf(square)
    if not square then return nil end
    local ok, id = pcall(function() return square:getRoomID() end)
    if ok then return id end
    return nil
end

local function mirrorsAround(square, visit)
    local cell = getCell()
    for dx = -1, 1 do
        for dy = -1, 1 do
            local sq = cell:getGridSquare(square:getX() + dx, square:getY() + dy, square:getZ())
            if sq then
                local objs = sq:getObjects()
                for i = 0, objs:size() - 1 do
                    visit(sq, objs:get(i), dx * dx + dy * dy)
                end
            end
        end
    end
end

-- Debug mode only: what was around the click, to diagnose a mirror that isn't detected.
local function printSquaresAround(square)
    print(string.format("[BYDT] No mirror near %d,%d,%d. Objects around:", square:getX(), square:getY(), square:getZ()))
    mirrorsAround(square, function(sq, obj)
        local sprite = obj.getSprite and obj:getSprite()
        local line = string.format("  %d,%d %s", sq:getX(), sq:getY(), tostring(sprite and sprite:getName()))
        local attached = obj.getAttachedAnimSprite and obj:getAttachedAnimSprite()
        if attached then
            for n = 0, attached:size() - 1 do
                local parent = attached:get(n) and attached:get(n):getParentSprite()
                line = line .. " +" .. tostring(parent and parent:getName())
            end
        end
        print(line)
    end)
end

-- Tall wall mirrors are drawn over the squares in front of them, so the click often lands
-- on a neighbouring square: search one square around it, in the same room, nearest first.
-- The click on the tall mirror (TALL_MIRRORS) may even land behind its wall: that one is
-- also accepted when the player stands in its room.
local function findWorldMirror(worldobjects, player)
    local playerSquare = player and player.getCurrentSquare and player:getCurrentSquare() or nil
    local playerRoom = roomOf(playerSquare)
    local seen, best, bestDistance = {}, nil, nil
    local firstSquare = nil
    for _, object in ipairs(worldobjects) do
        local clicked = object.getSquare and object:getSquare() or nil
        if clicked and not seen[clicked] then
            seen[clicked] = true
            firstSquare = firstSquare or clicked
            local room = roomOf(clicked)
            mirrorsAround(clicked, function(sq, obj, distance)
                if (bestDistance == nil or distance < bestDistance) and objectIsMirror(obj) then
                    local front = mirrorFrontSquare(obj)
                    local inRoom = roomOf(sq) == room or (front and roomOf(front) == room)
                    if not inRoom and playerRoom ~= nil and tallMirrorFacing(obj) then
                        inRoom = roomOf(sq) == playerRoom
                    end
                    if inRoom then
                        best, bestDistance = obj, distance
                    end
                end
            end)
        end
    end
    if not best and firstSquare and getDebug and getDebug() then
        printSquaresAround(firstSquare)
    end
    return best
end

local function walkToMirror(player, mirror)
    local square = mirror.getSquare and mirror:getSquare() or nil
    if not square then
        return
    end

    local target = mirrorFrontSquare(mirror)

    if target == square then
        ISTimedActionQueue.add(ISWalkToTimedAction:new(player, target))
    elseif target and AdjacentFreeTileFinder.privTrySquare(square, target) then
        ISTimedActionQueue.add(ISWalkToTimedAction:new(player, target))
    else
        luautils.walkAdj(player, square, true)
    end
end

local function onCheckTeethAtMirror(worldobjects, player, mirror)
    if mirror then
        walkToMirror(player, mirror)
    end
    queueCheckTeeth(player, nil, mirror)
end

local function windowReflectionUsable(window, player)
    if not window then
        return false
    end

    if window.isDestroyed and window:isDestroyed() then return false end
    if window.isSmashed and window:isSmashed() then return false end
    if window.isGlassRemoved and window:isGlassRemoved() then return false end

    if window.getBarricadeForCharacter and window:getBarricadeForCharacter(player) then
        return false
    end

    if window.HasCurtains then
        local curtain = window:HasCurtains()
        if curtain and curtain.IsOpen and (not curtain:IsOpen()) then
            return false
        end
    end

    return true
end

local function asReflectiveWindow(obj)
    if not obj then return nil end
    if instanceof(obj, "IsoWindow") then return obj end
    return nil
end

-- Window reflections: only from the window's square or its opposite one.
local function findWorldWindow(worldobjects, player)
    local pSquare = player:getSquare()
    if not pSquare then
        return nil
    end

    for _, object in ipairs(worldobjects) do
        local candidates = {}

        local direct = asReflectiveWindow(object)
        if direct then candidates[#candidates + 1] = direct end

        local square = object.getSquare and object:getSquare() or nil
        if square then
            local objs = square:getObjects()
            for i = 1, objs:size() do
                local w = asReflectiveWindow(objs:get(i - 1))
                if w then candidates[#candidates + 1] = w end
            end
        end

        for _, w in ipairs(candidates) do
            local wSquare = w.getSquare and w:getSquare() or nil
            local wOpposite = w.getOppositeSquare and w:getOppositeSquare() or nil
            if (wSquare == pSquare or wOpposite == pSquare)
                and windowReflectionUsable(w, player)
            then
                return w
            end
        end
    end

    return nil
end

local function onCheckTeethAtWindow(worldobjects, player, window)
    queueCheckTeeth(player, nil, window)
end

local function onFillWorldMenu(playerNum, context, worldobjects, test)

    if test then
        return
    end

    local player = getSpecificPlayer(playerNum)

    if not player then
        return
    end

    -- Inside a car the character can't be seen, so there is nothing to animate.
    if player:getVehicle() then
        return
    end

    local mirror = findWorldMirror(worldobjects, player)
    if mirror then
        context:addOption(
            checkLabel("Mirror", player),
            worldobjects,
            onCheckTeethAtMirror,
            player,
            mirror
        )
        return
    end

    if not BYDT.sandbox("WindowReflectionCheckTeeth", false) then
        return
    end

    local clickedVehicle = nil
    if ISVehicleMenu and ISVehicleMenu.getVehicleToInteractWith then
        clickedVehicle = ISVehicleMenu.getVehicleToInteractWith(player)
    end

    if clickedVehicle then
        context:addOption(
            checkLabel("CarWindow", player),
            player,
            queueCheckTeeth
        )
        return
    end

    local window = findWorldWindow(worldobjects, player)
    if window then
        context:addOption(
            checkLabel("Window", player),
            worldobjects,
            onCheckTeethAtWindow,
            player,
            window
        )
    end
end

Events.OnFillWorldObjectContextMenu.Add(onFillWorldMenu)

-- For upper layers (car check, dental operations at a mirror).
BYDT.Mirror = {
    find = findWorldMirror,
    isMirror = objectIsMirror,
    frontSquare = mirrorFrontSquare,
    roomOf = roomOf,
    walkTo = walkToMirror,
}
BYDT.CheckTeeth = { queue = queueCheckTeeth, label = checkLabel }
