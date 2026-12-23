-- Coconut oil can be found while foraging, like the other junk food survivors left.
require "Foraging/forageDefinitions"
require "Foraging/forageSystem"

if forageSystem and forageSystem.addForageDef then
    forageSystem.addForageDef("OilCoconut", {
        type = "Base.OilCoconut",
        xp = 10,
        categories = { "JunkFood", "Trash" },
        zones = { TrailerPark = 1, TownZone = 1, ForagingNav = 1 },
        spawnFuncs = { forageSystem.doWorldAgeSpawn, forageSystem.doGenericItemSpawn },
        forceOutside = false,
        canBeAboveFloor = true,
    })
end
