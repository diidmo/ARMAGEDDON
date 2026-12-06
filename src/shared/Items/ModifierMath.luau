--!strict
--[[
	ModifierMath – modifier operations and stacking (P2.1). Pure Luau, unit-tested.

	Operations:
	  flat       added to the base value
	  increased  additive with every other increased/reduced modifier of the same calculation
	  reduced    the same as a negative increased
	  more       each one multiplies separately: × (1 + value)
	  less       each one multiplies separately: × (1 − value)

	final = (base + Σflat) × max(0, 1 + Σincreased − Σreduced) × Π(1 + more) × Π(1 − less)
	A modifier is added to an accumulator exactly once; apply() never mutates the accumulator.
]]

export type Accumulator = { flat: number, increased: number, more: number }

local ModifierMath = {}

ModifierMath.Operations = table.freeze({ flat = true, increased = true, reduced = true, more = true, less = true })

function ModifierMath.new(): Accumulator
	return { flat = 0, increased = 0, more = 1 }
end

function ModifierMath.add(acc: Accumulator, op: string, value: number)
	if op == "flat" then
		acc.flat += value
	elseif op == "increased" then
		acc.increased += value
	elseif op == "reduced" then
		acc.increased -= value
	elseif op == "more" then
		acc.more *= 1 + value
	elseif op == "less" then
		acc.more *= math.max(0, 1 - value)
	else
		error("ModifierMath: unknown operation " .. tostring(op))
	end
end

function ModifierMath.multiplier(acc: Accumulator): number
	return math.max(0, 1 + acc.increased) * acc.more
end

function ModifierMath.apply(base: number, acc: Accumulator): number
	return (base + acc.flat) * ModifierMath.multiplier(acc)
end

-- Round to a step (e.g. 1, 0.01) without floating-point noise.
function ModifierMath.roundTo(value: number, step: number): number
	if step <= 0 then
		return value
	end
	local scaled = math.floor(value / step + 0.5)
	local digits = 0
	local probe = step
	while probe % 1 ~= 0 and digits < 6 do
		probe *= 10
		digits += 1
	end
	local factor = 10 ^ digits
	return math.floor(scaled * step * factor + 0.5) / factor
end

return ModifierMath
