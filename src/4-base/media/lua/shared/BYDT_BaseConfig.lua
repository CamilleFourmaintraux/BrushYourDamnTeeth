-- Brush Your Damn Teeth: everything of 1.x on top of Light (charcoal toothpaste,
-- floss you make, toothpicks, mouthwash, filling a cavity, coconut oil).
-- Shared: the server uses the numbers, the client the menus. Defaults are 1.x's.
require "BYDT_Config"

BYDT = BYDT or {}
BYDT.Config = BYDT.Config or {}
local C = BYDT.Config

C.extraToothpastes = C.extraToothpastes or {}
C.extraFloss = C.extraFloss or {}

-- Charcoal ground into water: works, tastes awful.
C.extraToothpastes.ImprovisedToothpaste = { efficiency = 0.60, uses = 40 }
C.improvisedUnhappiness = 5

C.extraFloss.HomemadeDentalFloss  = { gain = 0.06, uses = 10 }
C.extraFloss.MakeshiftDentalFloss = { gain = 0.04, uses = 5 }

-- A toothpick picks out what's stuck: a little gain, worth it again after as long
-- as flossing (FlossRecoveryHours), and kept apart from flossing.
C.pick = { gain = 0.02, uses = 1, actionTime = 120 }

-- Mouthwash: a rinse raises hygiene, up to `dailyLimit` a dental day, and helps a
-- mouth infection heal (once every `infectionCooldownHours`).
C.mouthwash = {
    actionTime = 200,
    dailyLimit = 0.04,
    items = {
        Mouthwash          = { gain = 0.06, uses = 25 },
        HomemadeMouthwash  = { gain = 0.06, uses = 20 },
        MakeshiftMouthwash = { gain = 0.02, uses = 5 },
    },
}
C.infection.healMouthwash = { 1.50, 0.50, 0.25, 0.15 }
C.infection.healMouthwashMult = 1.0
C.infection.mouthwashCooldownHours = 4
-- Without mouthwash, a moderate infection can't heal past this; severe and lethal
-- ones need both mouthwash and antibiotics to heal fully.
C.infection.capModerateWithoutMouthwash = 0.90

-- Filling a cavity (stages 2 and 3): a dental drill and a tooth filler that wear
-- down, and tooth cement that is used up.
C.ops.firstAidMin.fill = 2
C.ops.firstAidRec.fill = 5
C.ops.time.fill = 450
C.ops.pain.fill = { initial = 35, burstHours = 1, sustained = 12, sustainedHours = 72 }
C.ops.critSuccess.fill = { painMult = 0.35, timeMult = 0.5 }
C.fill = { drillUses = 40, fillerUses = 40, cementUses = 20 }
C.xp.fill = 100
C.xp.pick = 0

local function loadBase(sv, num, bool)
    local paste = C.extraToothpastes.ImprovisedToothpaste
    paste.efficiency = num("ImprovisedToothpasteEfficiency", paste.efficiency)
    paste.uses = math.max(1, num("ImprovisedToothpasteUses", paste.uses))
    C.improvisedUnhappiness = num("ImprovisedToothpasteUnhappiness", C.improvisedUnhappiness)

    local f = C.extraFloss
    f.HomemadeDentalFloss.gain = num("HomemadeFlossGain", f.HomemadeDentalFloss.gain)
    f.HomemadeDentalFloss.uses = math.max(1, num("HomemadeFlossUses", f.HomemadeDentalFloss.uses))
    f.MakeshiftDentalFloss.gain = num("MakeshiftFlossGain", f.MakeshiftDentalFloss.gain)
    f.MakeshiftDentalFloss.uses = math.max(1, num("MakeshiftFlossUses", f.MakeshiftDentalFloss.uses))

    C.pick.gain = num("ToothpickGain", C.pick.gain)
    C.pick.uses = math.max(1, num("ToothpickUses", C.pick.uses))
    C.pick.actionTime = num("ToothpickActionTime", C.pick.actionTime)

    local m, items = C.mouthwash, C.mouthwash.items
    m.actionTime = num("MouthwashActionTime", m.actionTime)
    m.dailyLimit = num("MouthwashGainLimitPerDay", m.dailyLimit)
    items.Mouthwash.gain = num("MouthwashGain", items.Mouthwash.gain)
    items.HomemadeMouthwash.gain = num("HomemadeMouthwashGain", items.HomemadeMouthwash.gain)
    items.MakeshiftMouthwash.gain = num("MakeshiftMouthwashGain", items.MakeshiftMouthwash.gain)
    items.Mouthwash.uses = math.max(1, num("MouthwashUses", items.Mouthwash.uses))
    items.HomemadeMouthwash.uses = math.max(1, num("HomemadeMouthwashUses", items.HomemadeMouthwash.uses))
    items.MakeshiftMouthwash.uses = math.max(1, num("MakeshiftMouthwashUses", items.MakeshiftMouthwash.uses))
    C.infection.healMouthwashMult = num("InfectionHealMouthwash", C.infection.healMouthwashMult)
    C.infection.mouthwashCooldownHours = num("InfectionMouthwashCooldownHours", C.infection.mouthwashCooldownHours)

    local ops = C.ops
    ops.firstAidMin.fill = num("OpFillFirstAidMin", ops.firstAidMin.fill)
    ops.firstAidRec.fill = num("OpFillFirstAidRec", ops.firstAidRec.fill)
    ops.time.fill = num("OpFillActionTime", ops.time.fill)
    C.fill.drillUses = math.max(1, num("DentalDrillDurability", C.fill.drillUses))
    C.fill.fillerUses = math.max(1, num("ToothFillerDurability", C.fill.fillerUses))
    C.fill.cementUses = math.max(1, num("ToothCementUses", C.fill.cementUses))
    C.xp.fill = num("FirstAidXpFill", C.xp.fill)
    C.xp.pick = num("FirstAidXpToothpick", C.xp.pick)
end

C.loaders = C.loaders or {}
table.insert(C.loaders, loadBase)
if C.load then C.load() end

function C.mouthwashDef(itemType)
    return C.mouthwash.items[itemType]
end
