--!strict
--[[
	WaveMath – pure wave formulas (unit-tested with Lune). Values come from Config/Arena.Waves.
]]

local WaveMath = {}

export type WaveSettings = {
	BaseEnemies: number,
	EnemiesPerWave: number,
}

-- Enemies in wave n (1-based): BaseEnemies + (n - 1) * EnemiesPerWave. Wave 1 = 5, wave 10 = 50.
function WaveMath.enemiesForWave(settings: WaveSettings, wave: number): number
	if wave < 1 then
		return 0
	end
	return settings.BaseEnemies + (math.floor(wave) - 1) * settings.EnemiesPerWave
end

export type CompositionEntry = { fromWave: number, shares: { { id: string, share: number } } }
export type TypeCount = { id: string, count: number }

--[[
	Enemy types and counts for a wave (M7). Uses the last composition entry whose fromWave <= wave;
	counts are the total split by share with largest-remainder rounding, so they always sum to
	`total` (ties keep the configured order). Types with 0 enemies are omitted.
	Wave 3 (15 enemies, 80/20) -> LesserDemon 12, InfernalImp 3.
]]
function WaveMath.composition(composition: { CompositionEntry }, wave: number, total: number): { TypeCount }
	local entry: CompositionEntry? = nil
	for _, candidate in composition do
		if candidate.fromWave <= wave and (entry == nil or candidate.fromWave >= entry.fromWave) then
			entry = candidate
		end
	end
	if not entry or total <= 0 then
		return {}
	end
	local shareSum = 0
	for _, item in entry.shares do
		shareSum += math.max(0, item.share)
	end
	if shareSum <= 0 then
		return {}
	end
	local counts: { TypeCount } = {}
	local remainders: { { index: number, remainder: number } } = {}
	local assigned = 0
	for index, item in entry.shares do
		local exact = total * math.max(0, item.share) / shareSum
		local whole = math.floor(exact + 1e-9)
		counts[index] = { id = item.id, count = whole }
		assigned += whole
		table.insert(remainders, { index = index, remainder = exact - whole })
	end
	table.sort(remainders, function(a, b)
		if math.abs(a.remainder - b.remainder) > 1e-9 then
			return a.remainder > b.remainder
		end
		return a.index < b.index
	end)
	local left = total - assigned
	for i = 1, left do
		local slot = counts[remainders[((i - 1) % #remainders) + 1].index]
		slot.count += 1
	end
	local result: { TypeCount } = {}
	for _, item in counts do
		if item.count > 0 then
			table.insert(result, item)
		end
	end
	return result
end

--[[
	Spawn order that spreads each type evenly through the wave (deterministic): at every step
	the type furthest behind its proportional schedule spawns next.
	{ LesserDemon 12, InfernalImp 3 } -> imps at positions 5, 10, 15 (roughly).
]]
function WaveMath.spawnOrder(counts: { TypeCount }): { string }
	local total = 0
	for _, item in counts do
		total += item.count
	end
	local spawned: { number } = table.create(#counts, 0)
	local order: { string } = table.create(total)
	for step = 1, total do
		local bestIndex, bestDeficit = 0, -math.huge
		for index, item in counts do
			if spawned[index] < item.count then
				local deficit = step * item.count / total - spawned[index]
				if deficit > bestDeficit + 1e-9 then
					bestIndex, bestDeficit = index, deficit
				end
			end
		end
		spawned[bestIndex] += 1
		order[step] = counts[bestIndex].id
	end
	return order
end

-- How many queued enemies may spawn now without exceeding the active cap and batch size.
function WaveMath.spawnAllowance(queued: number, active: number, maxActive: number, batch: number): number
	return math.max(0, math.min(queued, batch, maxActive - active))
end

return WaveMath
