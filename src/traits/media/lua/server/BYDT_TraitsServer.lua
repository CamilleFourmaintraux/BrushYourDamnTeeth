-- Brush Your Damn Teeth - Traits, on the server (and in single player): the traits
-- change the edition's rules through its public functions, without editing them.
require "BYDT_Server"
require "BYDT_ServerTicks"
require "BYDT_TraitsRules"

if isClient() then return end

local S, R, C, T = BYDT.Server, BYDT.Rules, BYDT.Config, BYDT.Traits
if not S or not R or not C then
    print("BYDT Traits: no Brush Your Damn Teeth edition with gameplay is enabled; the traits do nothing.")
    return
end

local function rand() return ZombRand(0, 100000) / 100000 end

-- The traits of the character a state belongs to, refreshed each time it's used.
local FLAGS = setmetatable({}, { __mode = "k" })

-- Runs fn with tbl[key] = value, then puts the old value back.
local function with(tbl, key, value, fn, ...)
    local old = tbl[key]
    tbl[key] = value
    local result = { pcall(fn, ...) }
    tbl[key] = old
    if not result[1] then error(result[2]) end
    return unpack(result, 2)
end

-- ============================================================ new characters
local baseInit = R.init
function R.init(d, now, day, random)
    local fresh = baseInit(d, now, day, random)
    if fresh then d.traitsStartPending = true end
    return fresh
end

local baseEnsure = S.ensure
function S.ensure(player)
    local d = baseEnsure(player)
    FLAGS[d] = T.flags(player)
    if d.traitsStartPending then
        d.traitsStartPending = nil
        T.applyStart(d, FLAGS[d], C, rand)
        S.pushState(player)
    end
    return d
end

-- ============================================================ hygiene
local baseRollover = R.rollover
function R.rollover(d, today)
    local m = T.declineMult(FLAGS[d])
    if m == 1 then return baseRollover(d, today) end
    local scaled = {}
    for level, loss in pairs(C.declinePerMouthLevel) do scaled[level] = loss * m end
    return with(C, "declinePerMouthLevel", scaled, baseRollover, d, today)
end

local baseAte = R.ate
function R.ate(d, now, portion, sugary, chewed)
    local m = T.foodMult(FLAGS[d], sugary)
    if m == 1 then return baseAte(d, now, portion, sugary, chewed) end
    return with(C.food, "loss", C.food.loss * m, baseAte, d, now, portion, sugary, chewed)
end

local baseFlossWith = R.flossWith
function R.flossWith(d, now, gain)
    local m = T.flossMult(FLAGS[d])
    if m == 1 then return baseFlossWith(d, now, gain) end
    return baseFlossWith(d, now, (gain or C.flossGain) * m)
end

-- ============================================================ cavities and infection
local baseCavityRisk = R.cavityRisk
function R.cavityRisk(d, now, random)
    local m = T.riskMult(FLAGS[d])
    if m == 1 then return baseCavityRisk(d, now, random) end
    return with(C.cavity, "chance", C.cavity.chance * m, baseCavityRisk, d, now, random)
end

local baseCavityProgress = R.cavityProgress
function R.cavityProgress(d, now)
    local m = T.cavityStageMult(FLAGS[d])
    if m == 1 then return baseCavityProgress(d, now) end
    return with(C.cavity, "stageHours", C.cavity.stageHours * m, baseCavityProgress, d, now)
end

local baseInfectionRisk = R.infectionRisk
function R.infectionRisk(d, now, random)
    local m = T.riskMult(FLAGS[d])
    if m == 1 then return baseInfectionRisk(d, now, random) end
    return with(C.infection, "chance", C.infection.chance * m, baseInfectionRisk, d, now, random)
end

-- ============================================================ operations
-- The operation being done: whose skill counts, on whom.
local current

local baseOpAsk = S.opAsk
function S.opAsk(surgeon, args)
    if T.blocksOperatingOthers(T.flags(surgeon)) then return S.note(surgeon, "UI_BYDT_Traits_PhobiaNoOther") end
    return baseOpAsk(surgeon, args)
end

local baseOp = S.op
function S.op(player, args)
    local onOther = args.targetId ~= nil or args.targetNum ~= nil
    if onOther and T.blocksOperatingOthers(T.flags(player)) then return S.note(player, "UI_BYDT_Traits_PhobiaNoOther") end
    current = { flags = T.flags(player), onOther = onOther }
    local ok, err = pcall(baseOp, player, args)
    current = nil
    if not ok then error(err) end
end

local baseOpResult = R.opResult
function R.opResult(op, firstAid, random, bonus)
    if current then bonus = (bonus or 0) + T.opBonus(current.flags, current.onOther) end
    return baseOpResult(op, firstAid, random, bonus)
end

local baseAddStress = S.addStress
function S.addStress(player, fraction)
    if current and fraction and fraction > 0 and T.flags(player).dentophobia then
        fraction = fraction * T.PHOBIA_STRESS
    end
    return baseAddStress(player, fraction)
end

-- ============================================================ teeth grinding
local function stressShare(player)
    local ok, share = pcall(function()
        local stats = player:getStats()
        local max = 100
        pcall(function() max = CharacterStat.STRESS:getMaximumValue() end)
        return stats:get(CharacterStat.STRESS) / math.max(1e-6, max)
    end)
    return ok and share or 0
end

function T.grindTick(player)
    local d = S.ensure(player)
    if not FLAGS[d].teethgrinder or not R.hasTeethLeft(d) then return end
    if player:isAsleep() then
        if stressShare(player) >= T.GRIND_STRESS then
            d.dentalHygiene = math.max(0, (d.dentalHygiene or 1) - T.GRIND_LOSS)
            d.traitsGround = true
        end
    elseif d.traitsGround then
        d.traitsGround = nil
        S.headPainAtLeast(player, T.GRIND_PAIN)
        S.note(player, "UI_BYDT_Traits_GrinderJaw")
        S.pushState(player)
    end
end

Events.EveryHours.Add(function()
    for _, player in ipairs(S.players()) do T.grindTick(player) end
end)
