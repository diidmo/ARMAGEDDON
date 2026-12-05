--!strict
local DamageMath = require("../src/shared/Util/DamageMath")

-- Deterministic pseudo-random sequence (Park-Miller; exact in double precision).
local function makeRandom(seed: number): () -> number
	local state = seed
	return function()
		state = (state * 16807) % 2147483647
		return (state - 1) / 2147483646
	end
end

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue

	local HOLY_BOLT = {
		min = 15,
		max = 25,
		damageType = "Holy",
		critChance = 0.05,
		critMultiplier = 1.5,
	}

	t:test("rollInteger covers exactly min..max", function()
		expectEqual(DamageMath.rollInteger(15, 25, 0), 15)
		expectEqual(DamageMath.rollInteger(15, 25, 0.999999), 25)
		expectEqual(DamageMath.rollInteger(15, 25, 0.5), 20)
		expectEqual(DamageMath.rollInteger(7, 7, 0.3), 7)
	end)

	t:test("non-crit hits stay within 15..25, crits within 23..38", function()
		local random = makeRandom(42)
		local seenMin, seenMax, crits = math.huge, -math.huge, 0
		for _ = 1, 20000 do
			local roll = DamageMath.rollHit(HOLY_BOLT, random)
			expectEqual(roll.damageType, "Holy")
			if roll.isCrit then
				crits += 1
				expectTrue(roll.amount >= 23 and roll.amount <= 38, "crit out of range: " .. roll.amount)
			else
				expectTrue(roll.amount >= 15 and roll.amount <= 25, "hit out of range: " .. roll.amount)
				seenMin = math.min(seenMin, roll.amount)
				seenMax = math.max(seenMax, roll.amount)
			end
		end
		expectEqual(seenMin, 15, "minimum reachable")
		expectEqual(seenMax, 25, "maximum reachable")
		-- 5% crit chance: expect ~1000 of 20000; allow a wide band.
		expectTrue(crits > 800 and crits < 1200, "crit frequency " .. crits)
	end)

	t:test("crit decision uses critChance", function()
		local always = table.clone(HOLY_BOLT) :: any
		always.critChance = 1
		local never = table.clone(HOLY_BOLT) :: any
		never.critChance = 0
		local random = makeRandom(7)
		for _ = 1, 200 do
			expectTrue(DamageMath.rollHit(always, random).isCrit)
			expectEqual(DamageMath.rollHit(never, random).isCrit, false)
		end
	end)

	t:test("crit multiplies the rolled damage", function()
		local params = table.clone(HOLY_BOLT) :: any
		params.critChance = 1
		-- u = 0 -> base 15 -> 22.5 -> rounds to 23
		local roll = DamageMath.rollHit(params, function()
			return 0
		end)
		expectEqual(roll.amount, 23)
	end)

	t:test("increased modifiers add, more modifiers multiply", function()
		expectEqual(DamageMath.applyModifiers(100, 0.5, nil), 150)
		expectEqual(DamageMath.applyModifiers(100, 0.25 + 0.25, nil), 150)
		expectTrue(math.abs(DamageMath.applyModifiers(100, 0, { 0.2, 0.1 }) - 132) < 1e-9)
		expectTrue(math.abs(DamageMath.applyModifiers(100, 0.5, { 0.2 }) - 180) < 1e-9)
		expectEqual(DamageMath.applyModifiers(100, -2, nil), 0) -- never negative
	end)
end
