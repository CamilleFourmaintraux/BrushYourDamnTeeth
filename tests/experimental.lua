-- Experimental: slower chewing with missing teeth, and no solid food once toothless.
-- Run after `python3 build.py`:  luajit tests/experimental.lua
local media = "dist/BrushYourDamnTeeth/Contents/mods/BrushYourDamnTeethExperimental/42/media/lua/"
package.path = media .. "shared/?.lua;" .. package.path

local failures = 0
local function check(cond, what)
    if not cond then failures = failures + 1; print("FAIL: " .. what) end
end
Events = setmetatable({}, { __index = function() return { Add = function() end } end })
package.loaded["TimedActions/ISEatFoodAction"] = true
ISEatFoodAction = { getDuration = function() return 460 end, isValidStart = function() return true end }
ItemTag = { SMOKABLE = "smokable" }
getText = function(k) return k end
SandboxVars = { BYDT = {} }
isClient = function() return false end
isServer = function() return true end

local md = { BrushYourDamnTeeth = { teethPulled = 0 } }
local ch = { getModData = function() return md end }
local function food(kind, fields)
    fields = fields or {}
    return { getType = function() return kind end, hasTag = function(_, t) return fields.tag == t end,
             getCustomMenuOption = function() return fields.menu end, getEatType = function() return fields.eat end }
end
require "BYDT_EatSlowdown"
local function action(item) return setmetatable({ character = ch, item = item }, { __index = ISEatFoodAction }) end
local function teeth(n) md.BrushYourDamnTeeth.teethPulled = n end

local apple, soup = food("Apple"), food("SoupBowl", { eat = "2handbowl" })
teeth(0)
check(action(apple):getDuration() == 460, "all teeth: normal time")
teeth(8)
check(action(apple):getDuration() == 690, "a quarter of the teeth lost: +50%")
teeth(16)
check(action(apple):getDuration() == 920, "half lost (toothless by default): twice as long")
teeth(32)
check(action(apple):getDuration() == 920, "never more than twice")
check(action(soup):getDuration() == 460, "soft food isn't slowed")
check(action(food("Cigarettes", { tag = "smokable" })):getDuration() == 460, "smoking isn't slowed")
check(action(food("Pop", { menu = "ContextMenu_Drink" })):getDuration() == 460, "drinking isn't slowed")

check(not action(apple):isValidStart() and action(soup):isValidStart(), "toothless: soft food only")
for _, kind in ipairs({ "Yoghurt", "JamFruit", "Icecream", "PotOfStew", "TinnedSoupOpen", "PeanutButter" }) do
    check(not BYDT.needsChewing(food(kind)), kind .. " is soft")
end
for _, kind in ipairs({ "CookieJelly", "DoughnutJelly", "Burger", "Steak", "IcecreamSandwich" }) do
    check(BYDT.needsChewing(food(kind)), kind .. " is chewed")
end
teeth(15)
check(action(apple):isValidStart(), "still chewing just before the limit")
SandboxVars.BYDT.MissingTeethNoSolidFood = false
teeth(32)
check(action(apple):isValidStart(), "the sandbox can allow solid food")

if failures == 0 then print("experimental: all checks passed") else print("experimental: " .. failures .. " failure(s)"); os.exit(1) end
