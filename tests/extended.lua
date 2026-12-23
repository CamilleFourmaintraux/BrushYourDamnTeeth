next = nil
-- Extended edition: item definitions, sandbox loading, fur, and the best item first.
-- Run after `python3 build.py`:  luajit tests/extended.lua
local media = "dist/BrushYourDamnTeeth_Extended/Contents/mods/BYDT_Extended/42/media/lua/"
package.path = media .. "shared/?.lua;" .. media .. "client/?.lua;" .. package.path

local failures = 0
local function check(cond, what)
    if not cond then failures = failures + 1; print("FAIL: " .. what) end
end
Events = setmetatable({}, { __index = function() return { Add = function() end } end })
SandboxVars = { BYDT = {} }
isClient = function() return true end
isServer = function() return false end

require "BYDT_Config"
require "BYDT_ExtendedConfig"
local C = BYDT.Config

-- Store items keep the No New Items values; new items have their own.
check(C.toothbrushDef("Toothbrush").efficiency == C.efficiency.Toothbrush, "store toothbrush efficiency")
check(C.toothpasteDef("Toothpaste").uses == C.toothpasteUses, "store toothpaste uses")
check(C.toothbrushDef("MakeshiftToothbrush").efficiency == 0.70, "makeshift toothbrush default")
check(C.toothpasteDef("HomemadeToothpaste").uses == 60, "homemade toothpaste default uses")

-- Sandbox values reach the new items through C.loaders.
SandboxVars.BYDT = { MakeshiftToothpasteUses = 12, HomemadeToothbrushEfficiency = 0.5,
                     RestrictFurCollectToPigs = true, ToothpasteSubstitutesEnabled = false }
C.load()
check(C.toothpasteDef("MakeshiftToothpaste").uses == 12, "sandbox toothpaste uses")
check(C.toothbrushDef("HomemadeToothbrush").efficiency == 0.5, "sandbox toothbrush efficiency")
check(C.substitute("BakingSoda") == nil, "substitutes can be switched off")

-- Fur: by animal type, none from birds, pigs only when restricted.
local function animal(t) return { getAnimalType = function() return t end } end
check(C.furFor(animal("hen")) == nil, "no fur from birds")
check(C.furFor(animal("ewe")) == nil, "pigs only: no sheep fur")
check(C.furFor(animal("sow")) == "Base.FurTuft_Browndark", "pigs only: pig fur")
C.fur.pigsOnly = false
check(C.furFor(animal("ewe")) == "Base.FurTuft_White", "sheep fur")
check(C.furFor(animal("rabdoe")) == "Base.FurTuft_Grey", "rabbit fur")
check(C.furFor(animal("cow")) == "Base.FurTuft_Browndark", "default fur")

-- Layer 1 picks the best of several types carried.
BYDT.Core = { TOOTHBRUSH_TYPES = { Toothbrush = true }, TOOTHPASTE_TYPES = { Toothpaste = true },
              TOOTHBRUSH_HAND_MODELS = {}, ITEM_PRIORITY = {} }
package.loaded["BYDT_Core"] = true
AnimalContextMenu = nil
require "BYDT_Extended"
check(BYDT.Core.TOOTHPASTE_TYPES.MakeshiftToothpaste and BYDT.Core.ITEM_PRIORITY.Toothpaste > BYDT.Core.ITEM_PRIORITY.HomemadeToothpaste
      and BYDT.Core.ITEM_PRIORITY.HomemadeToothpaste > BYDT.Core.ITEM_PRIORITY.MakeshiftToothpaste, "toothpaste priority")

if failures == 0 then print("extended: all checks passed") else print("extended: " .. failures .. " failure(s)"); os.exit(1) end
