--!strict
--[[
	PerfMath – pure helpers for the Studio performance profiler and benchmarks (M10).
	No Roblox APIs; unit-tested with Lune.

	  ring buffer   fixed-capacity sample storage (no growth while profiling)
	  summarize     count / mean / min / max / p50 / p95 / p99 (nearest-rank percentiles)
	  growthVerdict lifecycle test: is a counter still growing after the warm-up cycles?
]]

export type Ring = { capacity: number, values: { number }, nextIndex: number, count: number }
export type Summary = {
	count: number,
	mean: number,
	min: number,
	max: number,
	p50: number,
	p95: number,
	p99: number,
}

local PerfMath = {}

function PerfMath.newRing(capacity: number): Ring
	return { capacity = math.max(1, math.floor(capacity)), values = {}, nextIndex = 1, count = 0 }
end

function PerfMath.push(ring: Ring, value: number)
	if value ~= value then
		return -- NaN samples are ignored
	end
	ring.values[ring.nextIndex] = value
	ring.nextIndex = ring.nextIndex % ring.capacity + 1
	ring.count = math.min(ring.count + 1, ring.capacity)
end

function PerfMath.clear(ring: Ring)
	table.clear(ring.values)
	ring.nextIndex = 1
	ring.count = 0
end

-- Copy of the stored samples (any order).
function PerfMath.values(ring: Ring): { number }
	return table.move(ring.values, 1, ring.count, 1, table.create(ring.count))
end

-- Nearest-rank percentile of an ASCENDING sorted array (p in 0..100). 0 for an empty array.
function PerfMath.percentile(sorted: { number }, p: number): number
	local n = #sorted
	if n == 0 then
		return 0
	end
	local rank = math.clamp(math.ceil(p / 100 * n), 1, n)
	return sorted[rank]
end

-- Summary of samples (the input is not modified).
function PerfMath.summarize(samples: { number }): Summary
	local n = #samples
	if n == 0 then
		return { count = 0, mean = 0, min = 0, max = 0, p50 = 0, p95 = 0, p99 = 0 }
	end
	local sorted = table.clone(samples)
	table.sort(sorted)
	local total = 0
	for _, v in sorted do
		total += v
	end
	return {
		count = n,
		mean = total / n,
		min = sorted[1],
		max = sorted[n],
		p50 = PerfMath.percentile(sorted, 50),
		p95 = PerfMath.percentile(sorted, 95),
		p99 = PerfMath.percentile(sorted, 99),
	}
end

-- Average FPS over frame times in seconds (total frames / total time – not the mean of 1/dt).
function PerfMath.averageFps(frameTimes: { number }): number
	local total = 0
	for _, dt in frameTimes do
		total += dt
	end
	return if total > 0 then #frameTimes / total else 0
end

--[[
	Lifecycle verdict for one counter sampled after each cleanup cycle.
	The first `warmupCycles` samples are ignored (pools fill, caches warm up). Of the rest:
	  "Insufficient"  fewer than 3 samples
	  "Growing"       every step increases AND the total increase exceeds
	                  max(absTolerance, first × relTolerance) – a likely leak
	  "Stable"        otherwise (flat, noisy, or shrinking – normal GC behaviour)
]]
function PerfMath.growthVerdict(
	samples: { number },
	warmupCycles: number,
	relTolerance: number,
	absTolerance: number
): string
	local rest = {}
	for index = warmupCycles + 1, #samples do
		table.insert(rest, samples[index])
	end
	if #rest < 3 then
		return "Insufficient"
	end
	for index = 2, #rest do
		if rest[index] <= rest[index - 1] then
			return "Stable"
		end
	end
	local increase = rest[#rest] - rest[1]
	if increase > math.max(absTolerance, math.abs(rest[1]) * relTolerance) then
		return "Growing"
	end
	return "Stable"
end

return PerfMath
