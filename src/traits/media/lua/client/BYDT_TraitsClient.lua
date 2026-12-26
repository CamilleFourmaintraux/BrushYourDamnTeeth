-- Brush Your Damn Teeth - Traits, on the client: the operation menu shows the odds
-- with the Dentist and Dentophobia traits, and a dentophobe can't operate on others.
require "BYDT_Ops"
require "BYDT_TraitsRules"

local Ops, T = BYDT.Ops, BYDT.Traits
if not Ops then return end

local baseOddsText = Ops.oddsText
function Ops.oddsText(player, op, bonus)
    local extra = T.opBonus(T.flags(player), bonus ~= nil)
    if extra == 0 then return baseOddsText(player, op, bonus) end
    return baseOddsText(player, op, (bonus or 0) + extra)
end

local baseBlockReasonOther = Ops.blockReasonOther
function Ops.blockReasonOther(player, op)
    if T.blocksOperatingOthers(T.flags(player)) then return "Tooltip_BYDT_Traits_PhobiaNoOther" end
    return baseBlockReasonOther(player, op)
end
