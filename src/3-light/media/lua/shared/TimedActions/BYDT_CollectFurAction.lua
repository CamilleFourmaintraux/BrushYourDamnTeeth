-- Collect Fur: a networked timed action. In multiplayer the server runs
-- complete(), which gives the fur tuft and stresses the animal for everyone.
require "TimedActions/ISBaseTimedAction"

BYDT_CollectFurAction = ISBaseTimedAction:derive("BYDT_CollectFurAction")

function BYDT_CollectFurAction:isValid()
    return self.animal ~= nil and self.animal:getSquare() ~= nil
        and self.character:getSquare():DistTo(self.animal:getSquare()) < 3
end

function BYDT_CollectFurAction:waitToStart()
    self.character:faceThisObject(self.animal)
    return self.character:shouldBeTurning()
end

function BYDT_CollectFurAction:update()
    self.character:setIsAiming(false)
    self.character:faceThisObject(self.animal)
end

-- Same animation as petting.
function BYDT_CollectFurAction:start()
    self:setOverrideHandModels(nil, nil)
    pcall(function()
        self.animal:getBehavior():setBlockMovement(true)
        self.character:setVariable("petanimal", true)
        self.character:setVariable("animal", self.animal:getAnimalType())
        self.animal:setVariable("idleAction", "petting")
    end)
end

function BYDT_CollectFurAction:release()
    pcall(function()
        self.character:setVariable("petanimal", false)
        self.animal:clearVariable("idleAction")
        self.animal:getBehavior():setBlockMovement(false)
    end)
end

function BYDT_CollectFurAction:stop()
    self:release()
    ISBaseTimedAction.stop(self)
end

function BYDT_CollectFurAction:serverStop()
    pcall(function() self.animal:getBehavior():setBlockMovement(false) end)
end

function BYDT_CollectFurAction:perform()
    self:release()
    ISBaseTimedAction.perform(self)
end

function BYDT_CollectFurAction:complete()
    pcall(function() self.animal:getBehavior():setBlockMovement(false) end)
    local fur = BYDT.Config.furFor(self.animal)
    if not fur then return true end
    local item = self.character:getInventory():AddItem(fur)
    if item and isServer() then sendAddItemToContainer(self.character:getInventory(), item) end
    pcall(function() self.animal:changeStress(BYDT.Config.fur.stress) end)
    return true
end

function BYDT_CollectFurAction:getDuration()
    if self.character:isTimedActionInstant() then return 1 end
    return BYDT.Config.fur.actionTime
end

function BYDT_CollectFurAction:new(character, animal)
    local o = ISBaseTimedAction.new(self, character)
    o.animal = animal
    o.maxTime = o:getDuration()
    o.stopOnWalk = true
    o.stopOnRun = true
    o.stopOnAim = false
    return o
end
