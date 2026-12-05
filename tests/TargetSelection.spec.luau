--!strict
local TargetSelection = require("../src/shared/Util/TargetSelection")

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue

	-- Deterministic xorshift32 (Lune has no Roblox Random; a plain LCG is too correlated
	-- for the uniformity tests).
	local function makeRandomInt(seed: number)
		local state = seed
		return function(low: number, high: number): number
			state = bit32.bxor(state, bit32.lshift(state, 13))
			state = bit32.bxor(state, bit32.rshift(state, 17))
			state = bit32.bxor(state, bit32.lshift(state, 5))
			return low + math.floor((state / 4294967296) * (high - low + 1))
		end
	end

	t:test("picks distinct targets without replacement", function()
		local randomInt = makeRandomInt(1)
		local candidates = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10 }
		for _ = 1, 200 do
			local picked = TargetSelection.pickRandomDistinct(candidates, 6, randomInt)
			expectEqual(#picked, 6)
			local seen = {}
			for _, id in picked do
				expectEqual(seen[id], nil, "duplicate target " .. id)
				seen[id] = true
			end
		end
		expectEqual(#candidates, 10, "input is not modified")
		expectEqual(candidates[1], 1)
	end)

	t:test("fewer candidates than targets: strikes only the available ones", function()
		local randomInt = makeRandomInt(2)
		expectEqual(#TargetSelection.pickRandomDistinct({ "a", "b" }, 6, randomInt), 2)
		expectEqual(#TargetSelection.pickRandomDistinct({}, 3, randomInt), 0)
		expectEqual(#TargetSelection.pickRandomDistinct({ "a", "b" }, 0, randomInt), 0)
	end)

	t:test("uniform: every candidate is picked equally often (single target)", function()
		local randomInt = makeRandomInt(12345)
		local candidates = { 1, 2, 3, 4, 5, 6, 7, 8 } -- index 1 = "nearest", ordering must not matter
		local counts = {}
		local trials = 40000
		for _ = 1, trials do
			local id = TargetSelection.pickRandomDistinct(candidates, 1, randomInt)[1]
			counts[id] = (counts[id] or 0) + 1
		end
		local expected = trials / #candidates
		for id = 1, #candidates do
			local deviation = math.abs((counts[id] or 0) - expected) / expected
			expectTrue(
				deviation < 0.05,
				string.format("candidate %d picked %d times (expected ~%d)", id, counts[id] or 0, expected)
			)
		end
	end)

	t:test("uniform with multiple targets: each candidate in ~k/n of casts", function()
		local randomInt = makeRandomInt(777)
		local candidates = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10 }
		local counts = {}
		local trials = 20000
		for _ = 1, trials do
			for _, id in TargetSelection.pickRandomDistinct(candidates, 3, randomInt) do
				counts[id] = (counts[id] or 0) + 1
			end
		end
		local expected = trials * 3 / 10
		for id = 1, 10 do
			expectTrue(math.abs((counts[id] or 0) - expected) / expected < 0.05, "candidate " .. id)
		end
	end)

	t:test("inRadius is centre-based and edge inclusive", function()
		expectTrue(TargetSelection.inRadius(0, 0, 8, 8, 0))
		expectTrue(TargetSelection.inRadius(0, 0, 8, 5, 5))
		expectEqual(TargetSelection.inRadius(0, 0, 8, 6, 6), false)
		expectEqual(TargetSelection.inRadius(10, 10, 8, 10, 18.01), false)
	end)
end
