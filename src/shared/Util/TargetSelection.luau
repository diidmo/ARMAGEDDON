--!strict
--[[
	TargetSelection – pure helpers for automatically targeted skills (unit-tested with Lune).

	pickRandomDistinct: uniform random selection WITHOUT replacement (partial Fisher–Yates).
	Every candidate has the same chance; no sorting, no distance/health/type priority.
	randomInt(low, high) must return a uniform whole number in [low, high].
]]

local TargetSelection = {}

function TargetSelection.pickRandomDistinct<T>(
	candidates: { T },
	count: number,
	randomInt: (number, number) -> number
): { T }
	local pool = table.clone(candidates)
	local n = #pool
	local picks = math.min(math.max(0, math.floor(count)), n)
	local result = table.create(picks)
	for i = 1, picks do
		local j = randomInt(i, n)
		pool[i], pool[j] = pool[j], pool[i]
		table.insert(result, pool[i])
	end
	return result
end

-- True if (x, z) is inside the circle (cx, cz, radius) – centre-based, edge inclusive.
function TargetSelection.inRadius(cx: number, cz: number, radius: number, x: number, z: number): boolean
	local dx, dz = x - cx, z - cz
	return dx * dx + dz * dz <= radius * radius
end

return TargetSelection
