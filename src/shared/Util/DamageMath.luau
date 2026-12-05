--!strict
--[[
	DamageMath
	Pure damage rolls. Randomness is injected (random() -> [0, 1)) so results are testable.

	Modifier model [Preliminary – final stacking rules NOT approved]:
	    final = base * (1 + sum of "increased") * product of (1 + each "more")
	"increased" modifiers add together; each "more" modifier multiplies separately.
	M3 passes no modifiers; the hook exists so equipment/passives can plug in later.
]]

local DamageMath = {}

export type HitParams = {
	min: number,
	max: number,
	damageType: string,
	critChance: number, -- 0..1
	critMultiplier: number,
	increased: number?, -- e.g. 0.5 = 50% increased
	more: { number }?, -- e.g. { 0.2, 0.1 } = 20% more and 10% more
}

export type DamageRoll = {
	amount: number, -- whole number, >= 0
	isCrit: boolean,
	damageType: string,
}

-- Uniform whole number in [min, max] from u in [0, 1).
function DamageMath.rollInteger(min: number, max: number, u: number): number
	local low, high = math.floor(min), math.floor(max)
	if high < low then
		low, high = high, low
	end
	local value = low + math.floor(u * (high - low + 1))
	return math.clamp(value, low, high)
end

function DamageMath.applyModifiers(base: number, increased: number?, more: { number }?): number
	local value = base * (1 + (increased or 0))
	if more then
		for _, multiplier in more do
			value *= 1 + multiplier
		end
	end
	return math.max(0, value)
end

function DamageMath.rollHit(params: HitParams, random: () -> number): DamageRoll
	local base = DamageMath.rollInteger(params.min, params.max, random())
	local value = DamageMath.applyModifiers(base, params.increased, params.more)
	local isCrit = random() < params.critChance
	if isCrit then
		value *= params.critMultiplier
	end
	return {
		amount = math.max(0, math.floor(value + 0.5)),
		isCrit = isCrit,
		damageType = params.damageType,
	}
end

return DamageMath
