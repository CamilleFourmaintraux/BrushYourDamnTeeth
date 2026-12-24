-- Time passing for every character: pain, mood, cavities, infection, the daily rating.
require "BYDT_Food"
require "BYDT_Server"

if isClient() then return end

local S = BYDT.Server
local R = BYDT.Rules
local C = BYDT.Config

local FULL_BODY_MASK = 0xFFFFFFFFFFF
local function now() return getGameTime():getWorldAgeHours() end
local function today() return R.today(getGameTime()) end
local function rand() return ZombRand(0, 100000) / 100000 end

-- ======================================================= lethal infection
-- Health drains from the head, then the chest, then the whole body. Each drained
-- part has a ceiling that drops every 10 minutes; healing can't lift it above that.
local HEAD = function() return BodyPartType.ToIndex(BodyPartType.Head) end
local CHEST = function() return BodyPartType.ToIndex(BodyPartType.Torso_Upper) end

local function bodyPart(player, index)
    local parts = player:getBodyDamage():getBodyParts()
    index = tonumber(index)
    if not index or index < 0 or index >= parts:size() then return nil end
    return parts:get(index)
end

local function drainPart(player, drain, index)
    local key = tostring(index)
    if drain.ceilings[key] then return end
    local part = bodyPart(player, index)
    if part then drain.ceilings[key] = part:getHealth() end
end

local function clampToCeilings(player, drain)
    for key, ceiling in pairs(drain.ceilings) do
        local part = bodyPart(player, key)
        if part and part:getHealth() > ceiling then
            part:SetHealth(ceiling)
            if isServer() then syncBodyPart(part, FULL_BODY_MASK) end
        end
    end
end

local function allDrained(drain)
    for _, ceiling in pairs(drain.ceilings) do
        if ceiling > 0 then return false end
    end
    return true
end

local function stopDrain(d)
    d.infectionDrain = nil
    d.debugFastDrain = nil
end

-- Debug menu: drain 100 times faster and skip the wait before the chest, so a
-- lethal infection can be tested in minutes.
local DEBUG_FAST_DRAIN = 100

local function drainTick(player, d)
    if (d.infectionStage or 0) < 4 or not d.infectionLosingHealth then
        if d.infectionDrain or d.debugFastDrain then stopDrain(d) end
        return
    end
    local drain = d.infectionDrain
    if not drain then
        drain = { phase = 1, ceilings = {} }
        d.infectionDrain = drain
        drainPart(player, drain, HEAD())
    end
    local inf = C.infection
    local loss = inf.lethalHealthLoss * inf.lethalLossMult
    local lastDose = d.infectionLastAntibiotics
    if lastDose and now() - lastDose < inf.antibioticsCooldownHours then loss = loss * inf.lethalAntibioticSlow end
    if d.debugFastDrain then loss = loss * DEBUG_FAST_DRAIN end
    for key, ceiling in pairs(drain.ceilings) do
        drain.ceilings[key] = math.max(0, ceiling - loss)
    end
    clampToCeilings(player, drain)

    if drain.phase == 1 and ((d.lethalCyclesPassed or 0) >= inf.spreadCycles or d.debugFastDrain) then
        drain.phase = 2
        drainPart(player, drain, CHEST())
    elseif drain.phase == 2 and allDrained(drain) then
        drain.phase = 3
        local parts = player:getBodyDamage():getBodyParts()
        for i = 0, parts:size() - 1 do drainPart(player, drain, i) end
    elseif drain.phase == 3 and allDrained(drain) then
        player:Kill(player)
    end
end

-- ================================================================ ticks
local function everyMinute()
    local t = now()
    for _, player in ipairs(S.players()) do
        local d = S.data(player)
        if d.initialized then
            S.headPainAtLeast(player, R.painTarget(d, t))
            if d.infectionDrain then clampToCeilings(player, d.infectionDrain) end
        end
    end
end

local CHANGE_NOTES = {
    cavity = "UI_BYDT_Cavity_started",
    infection = "UI_BYDT_Infection_started",
    improved = "UI_BYDT_Infection_improved",
    cured = "UI_BYDT_Infection_cured",
}

local function everyTenMinutes()
    local t = now()
    for _, player in ipairs(S.players()) do
        local d = S.ensure(player)
        local before = d.cavityStage .. ":" .. d.infectionStage .. ":" .. (d.phantomStage or 0)
        local level = R.mouthLevel(d, t)
        R.noteMouthLevel(d, level)

        S.addUnhappiness(player, R.unhappyPerTick(d, t))
        S.unhappinessAtLeast(player, R.infectionUnhappyFloor(d))

        if R.cavityProgress(d, t) == "deadTooth" then R.deadTooth(d, t) end
        local healing = R.infectionProgress(d, t, rand)
        if healing then S.note(player, CHANGE_NOTES[healing]) end
        if R.infectionKills(d) then player:Kill(player) end
        R.phantomProgress(d, t)
        drainTick(player, d)

        d.lastSeen = t
        local after = d.cavityStage .. ":" .. d.infectionStage .. ":" .. (d.phantomStage or 0)
        if before ~= after then S.pushState(player) end
    end
end

-- Once a day the character can feel their teeth getting better or worse.
local function everyHour()
    local t, day = now(), today()
    for _, player in ipairs(S.players()) do
        local d = S.ensure(player)
        local change = R.rollover(d, day)
        if change > 0.001 then
            S.note(player, "UI_BYDT_Rollover_better")
        elseif change < -0.001 then
            S.note(player, R.toothless(d) and "UI_BYDT_Rollover_worseMouth" or "UI_BYDT_Rollover_worse")
        end
        local cavity = R.cavityRisk(d, t, rand)
        local infection = R.infectionRisk(d, t, rand)
        R.phantomRisk(d, t, rand)
        if cavity then S.note(player, CHANGE_NOTES.cavity) end
        if infection then S.note(player, CHANGE_NOTES.infection) end
        S.pushState(player)
    end
    S.resyncCavities()
end

Events.EveryOneMinute.Add(everyMinute)
Events.EveryTenMinutes.Add(everyTenMinutes)
Events.EveryHours.Add(everyHour)

-- ============================================================ food and drink
-- Sugary food and drinks, for any mod that names its items in English: by food
-- type, or by words in the name. Long words are found anywhere (RockyRoadIceCream,
-- VFXCheesecakeSlice); short ones only at the start of a part of the name, so
-- Crappie isn't a pie and PoppySeed isn't a pop. Other mods can add to these lists.
S.SUGARY_FOOD_TYPES = { Candy = true, Sugar = true, Chocolate = true, Cocoa = true, Juice = true }
S.SUGARY_WORDS_ANYWHERE = {
    "chocolat", "icecream", "cheesecake", "cupcake", "cookie", "doughnut", "donut", "muffin",
    "brownie", "marshmallow", "lollipop", "popsicle", "licorice", "pudding", "dessert",
    "pancake", "waffle", "frosting", "cobbler", "strudel", "milkshake", "caramel", "toffee",
    "candies", "candied", "syrup", "granola", "sundae", "eclair", "lemonade", "rootbeer",
    "creamer", "gummy", "jujube", "allsorts", "cereal", "frosty", "swissroll",
}
S.SUGARY_WORDS_START = {
    "cake", "candy", "pie", "jam", "jelly", "gum", "honey", "sugar", "soda", "cola", "juice",
    "fudge", "fudgee", "scone", "danish",
}
-- Never sugary, even with a sugary word in the name: savoury dishes and sauces.
S.NOT_SUGARY_WORDS = {
    "potato", "tartar", "chili", "onion", "pizza", "sausage", "potpie", "meatpie", "shepherd",
    "cottagepie", "bbq", "barbecue", "mustard", "seasoning", "ricecake",
}
-- Drinks: fluid names (sports drinks, bottled iced tea, flavoured milk, liqueurs count).
S.WATER_FLUIDS = { water = true, taintedwater = true, carbonatedwater = true, ice = true, vfx_ice = true }
S.SUGARY_FLUID_WORDS = {
    "cola", "soda", "juice", "gingerale", "chocolate", "honey", "syrup", "punch", "lemonade",
    "rootbeer", "sports", "icedtea", "drink", "strawberrymilk", "bananamilk", "shake", "creamer",
    "grenadine", "liqueur", "curacao",
}

local function hasWord(name, words)
    name = string.lower(name or "")
    for _, word in ipairs(words) do
        if string.find(name, word, 1, true) then return true end
    end
    return false
end

-- Does a part of this CamelCase name start with one of the words?
local function namePartStartsWith(name, words)
    for part in string.gmatch(name or "", "%u?[%l%d]+") do
        part = string.lower(part)
        for _, word in ipairs(words) do
            if string.sub(part, 1, #word) == word then return true end
        end
    end
    return false
end

function S.isSugaryName(name)
    if hasWord(name, S.NOT_SUGARY_WORDS) then return false end
    return hasWord(name, S.SUGARY_WORDS_ANYWHERE) or namePartStartsWith(name, S.SUGARY_WORDS_START)
end

function S.isSugaryFluid(name)
    name = string.lower(name or "")
    return hasWord(name, S.SUGARY_FLUID_WORDS) and not string.find(name, "diet", 1, true)
        and not string.find(name, "tomato", 1, true)
end

function S.isSugaryFood(item)
    local ok, foodType = pcall(function() return item:getFoodType() end)
    if ok and foodType and S.SUGARY_FOOD_TYPES[foodType] then return true end
    return S.isSugaryName(item:getType())
end

function S.ate(player, portion, sugary, chewed)
    local d = S.ensure(player)
    R.ate(d, now(), portion, sugary, chewed)
    S.pushState(player)
end

local ANTIBIOTICS = { Antibiotics = true, PillsAntibiotics = true }

-- Food that feeds or quenches (not cigarettes, not pills).
local function mealOf(action)
    local item = action.item
    if not item or ANTIBIOTICS[item:getType()] or not instanceof(item, "Food") then return nil end
    local ok, feeds = pcall(function() return item:getHungChange() < 0 or item:getThirstChange() < 0 end)
    if not (ok and feeds) then return nil end
    return { portion = action.percentage or 1, sugary = S.isSugaryFood(item), chewed = BYDT.needsChewing(item) }
end

-- A drink counts by what was drunk: a can (0.33 L) is a whole serving, a sip
-- from a big bottle only part of one.
local SERVING_LITRES = 0.33

local function drinkOf(action)
    local fc = action.fluidContainer
    if not fc then return nil end
    local name
    pcall(function()
        local fluid = fc:getPrimaryFluid()
        if fluid then name = string.lower(tostring(fluid:getFluidTypeString())) end
    end)
    if not name or S.WATER_FLUIDS[name] then return nil end
    local sugary = S.isSugaryFluid(name)
    return { fc = fc, before = fc:getAmount(), sugary = sugary }
end

local function hookMeal(className, read)
    local class = _G[className]
    if not class or not class.complete or class.BYDT_mealHooked then return end
    local original = class.complete
    class.complete = function(self, ...)
        local meal = self.character and read(self)
        local result = original(self, ...)
        if meal then
            local portion = meal.portion
            if meal.fc then portion = math.min(1, math.max(0, meal.before - meal.fc:getAmount()) / SERVING_LITRES) end
            if portion > 0 then S.ate(self.character, portion, meal.sugary, meal.chewed) end
        end
        return result
    end
    class.BYDT_mealHooked = true
end

local function hookMeals()
    hookMeal("ISEatFoodAction", mealOf)
    hookMeal("ISDrinkFluidAction", drinkOf)
end
hookMeals()
Events.OnGameBoot.Add(hookMeals)

-- ============================================================ antibiotics

local function hookComplete(className)
    local class = _G[className]
    if not class or not class.complete or class.BYDT_hooked then return end
    local original = class.complete
    class.complete = function(self, ...)
        local result = original(self, ...)
        if self.item and ANTIBIOTICS[self.item:getType()] and self.character then
            S.antibiotics(self.character)
        end
        return result
    end
    class.BYDT_hooked = true
end

local function hookAntibiotics()
    hookComplete("ISTakePillAction")
    hookComplete("ISEatFoodAction")
end
hookAntibiotics()
Events.OnGameBoot.Add(hookAntibiotics)
