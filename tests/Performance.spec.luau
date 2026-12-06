--!strict
-- M10 performance tooling: percentiles, ring buffers, growth verdicts, deterministic benchmarks.
local Arena = require("../src/shared/Config/Arena")
local BenchMath = require("../src/shared/Util/BenchMath")
local Benchmark = require("../src/shared/Config/Benchmark")
local Enemies = require("../src/shared/Config/Enemies")
local PerfMath = require("../src/shared/Util/PerfMath")

local function near(a: number, b: number): boolean
	return math.abs(a - b) < 1e-6
end

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue

	t:test("percentiles use nearest rank on sorted samples", function()
		local samples = {}
		for i = 100, 1, -1 do
			table.insert(samples, i)
		end
		local s = PerfMath.summarize(samples)
		expectEqual(s.count, 100)
		expectEqual(s.min, 1)
		expectEqual(s.max, 100)
		expectEqual(s.p50, 50)
		expectEqual(s.p95, 95)
		expectEqual(s.p99, 99)
		expectTrue(near(s.mean, 50.5))
		expectEqual(samples[1], 100, "input not modified")
	end)

	t:test("summary of no samples is all zeros", function()
		local s = PerfMath.summarize({})
		expectEqual(s.count, 0)
		expectEqual(s.p99, 0)
	end)

	t:test("ring buffer keeps only the newest samples and never grows", function()
		local ring = PerfMath.newRing(3)
		for i = 1, 10 do
			PerfMath.push(ring, i)
		end
		expectEqual(ring.count, 3)
		local values = PerfMath.values(ring)
		table.sort(values)
		expectEqual(values[1], 8)
		expectEqual(values[3], 10)
		PerfMath.push(ring, 0 / 0)
		expectEqual(ring.count, 3, "NaN ignored")
		PerfMath.clear(ring)
		expectEqual(#PerfMath.values(ring), 0)
	end)

	t:test("average FPS = frames / total time (stutter lowers it correctly)", function()
		expectTrue(near(PerfMath.averageFps({ 1 / 60, 1 / 60, 1 / 60 }), 60))
		-- 59 frames at 1/60 s + one 0.5 s hitch: 60 frames in ~1.483 s ≈ 40.4 FPS
		local times = table.create(59, 1 / 60)
		table.insert(times, 0.5)
		local fps = PerfMath.averageFps(times)
		expectTrue(fps > 40 and fps < 41)
		expectEqual(PerfMath.averageFps({}), 0)
	end)

	t:test("growth verdict: warm-up ignored, steady growth flagged, noise and GC drops stable", function()
		expectEqual(PerfMath.growthVerdict({ 500, 900, 901, 899, 900 }, 1, 0.05, 2), "Stable", "pool warm-up then flat")
		expectEqual(PerfMath.growthVerdict({ 500, 900, 1000, 1100, 1200 }, 1, 0.05, 2), "Growing", "leak")
		expectEqual(PerfMath.growthVerdict({ 0, 0, 0, 0 }, 1, 0.05, 2), "Stable", "counters back to 0")
		expectEqual(PerfMath.growthVerdict({ 500, 900, 950, 800, 1000 }, 1, 0.05, 2), "Stable", "GC dip")
		expectEqual(PerfMath.growthVerdict({ 10, 11, 12, 13, 14 }, 0, 0.05, 2), "Growing", "small counter, abs > 2")
		expectEqual(PerfMath.growthVerdict({ 1000, 1001, 1002, 1003 }, 0, 0.05, 2), "Stable", "tiny relative growth")
		expectEqual(PerfMath.growthVerdict({ 1, 2 }, 0, 0.05, 2), "Insufficient")
	end)

	t:test("benchmark layout is deterministic and inside the arena, clear of the centre", function()
		local half = Arena.Size / 2 - Arena.WalkableInset
		local a = BenchMath.layout(400, Benchmark.Seed, half, Benchmark.SpawnMargin, Benchmark.ClearRadius)
		local b = BenchMath.layout(400, Benchmark.Seed, half, Benchmark.SpawnMargin, Benchmark.ClearRadius)
		expectEqual(#a, 400)
		for i, p in a do
			expectTrue(p.x == b[i].x and p.z == b[i].z, "same seed, same positions")
			expectTrue(math.abs(p.x) <= half - Benchmark.SpawnMargin and math.abs(p.z) <= half - Benchmark.SpawnMargin)
			expectTrue(p.x * p.x + p.z * p.z >= Benchmark.ClearRadius ^ 2)
		end
		local c = BenchMath.layout(10, Benchmark.Seed + 1, half, Benchmark.SpawnMargin, Benchmark.ClearRadius)
		expectTrue(c[1].x ~= a[1].x or c[1].z ~= a[1].z, "different seed differs")
	end)

	t:test("benchmark compositions sum to the requested count", function()
		for _, count in Benchmark.Counts do
			for _, kind in Benchmark.Types do
				local total = 0
				for _, entry in
					BenchMath.composition(kind, count, "LesserDemon", "InfernalImp", Benchmark.MixedImpFraction)
				do
					total += entry.count
					expectTrue(Enemies.Definitions[entry.id] ~= nil, entry.id)
				end
				expectEqual(total, count, kind .. " " .. count)
			end
		end
		local mixed = BenchMath.composition("Mixed", 300, "D", "I", 1 / 3)
		expectEqual(mixed[2].count, 100)
	end)

	t:test("benchmark settings cycle and cover the required scenarios", function()
		expectEqual(BenchMath.cycle(Benchmark.Counts, 50), 100)
		expectEqual(BenchMath.cycle(Benchmark.Counts, 400), 50)
		expectEqual(BenchMath.cycle(Benchmark.Counts, 999), 50)
		for _, required in { 50, 100, 200, 400 } do
			expectTrue(table.find(Benchmark.Counts, required) ~= nil, tostring(required))
		end
		expectTrue(table.find(Benchmark.Windows, 30) ~= nil and table.find(Benchmark.Windows, 60) ~= nil)
		expectTrue(Benchmark.WarmupSeconds > 0)
		expectTrue(Benchmark.Counts[#Benchmark.Counts] <= Enemies.Simulation.MaxEnemies, "fits the enemy cap")
	end)

	t:test("lifecycle test is bounded and has warm-up cycles", function()
		local L = Benchmark.Lifecycle
		expectTrue(L.Cycles >= L.WarmupCycles + 3, "enough cycles for a verdict")
		expectTrue(L.GroupSize <= Enemies.Simulation.MaxEnemies)
		expectTrue(Benchmark.MaxBenchFrames >= 60 * 60, "a 60 s window at 60 FPS fits")
	end)
end
