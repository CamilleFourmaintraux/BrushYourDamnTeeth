-- Check teeth in the rear-view mirror while sitting in a car.
require "BYDT_CheckTeeth"

Events.OnFillWorldObjectContextMenu.Add(function(playerNum, context, worldobjects, test)
    if test then return end
    local player = getSpecificPlayer(playerNum)
    if not player or not player:getVehicle() then return end
    context:addOption(BYDT.CheckTeeth.label("Car", player), player, BYDT.CheckTeeth.queue)
end)
