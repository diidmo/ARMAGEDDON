--!strict
--[[
	BenchMath – deterministic layouts and compositions for the Studio benchmarks (M10).
	The same seed always gives the same enemy positions and types, so runs are comparable.
	Pure Luau (own xorshift32 generator, no Roblox Random); unit-tested.
]]

export type TypeCount = { id: string, count: number }
export type Point = { x: number, z: number }

local BenchMath = {}

local function xorshift(state: number): number
	state = bit32.bxor(state, bit32.lshift(state, 13))
	state = bit32.bxor(state, bit32.rshift(state, 17))
	state = bit32.bxor(state, bit32.lshift(state, 5))
	return state
end

-- Generator returning numbers in [0, 1). seed: any whole number (0 is replaced).
function BenchMath.generator(seed: number): () -> number
	local state = bit32.band(math.floor(seed), 0xFFFFFFFF)
	if state == 0 then
		state = 0x9E3779B9
	end
	return function()
		state = xorshift(state)
		return state / 4294967296
	end
end

--[[
	`count` positions inside the square |x|, |z| <= half − margin, at least `clearRadius` from
	the arena centre (where the benchmark player stands), deterministic for a seed.
]]
function BenchMath.layout(count: number, seed: number, half: number, margin: number, clearRadius: number): { Point }
	local random = BenchMath.generator(seed)
	local limit = math.max(1, half - margin)
	local clearSq = clearRadius * clearRadius
	local points: { Point } = {}
	local attempts = 0
	while #points < count and attempts < count * 50 do
		attempts += 1
		local x = (random() * 2 - 1) * limit
		local z = (random() * 2 - 1) * limit
		if x * x + z * z >= clearSq then
			table.insert(points, { x = x, z = z })
		end
	end
	return points
end

--[[
	Enemy types for a benchmark: "Demons", "Imps" or "Mixed" (impFraction of the count are
	imps, rounded). Returns a list of { id, count } with a total of exactly `count`.
]]
function BenchMath.composition(
	kind: string,
	count: number,
	demonId: string,
	impId: string,
	impFraction: number
): { TypeCount }
	count = math.max(0, math.floor(count))
	if kind == "Imps" then
		return { { id = impId, count = count } }
	elseif kind == "Mixed" then
		local imps = math.clamp(math.floor(count * impFraction + 0.5), 0, count)
		return { { id = demonId, count = count - imps }, { id = impId, count = imps } }
	end
	return { { id = demonId, count = count } }
end

-- Next value in a list (wraps around); the first value if `current` is not in the list.
function BenchMath.cycle<T>(list: { T }, current: T): T
	local index = table.find(list, current)
	if not index then
		return list[1]
	end
	return list[index % #list + 1]
end

return BenchMath
