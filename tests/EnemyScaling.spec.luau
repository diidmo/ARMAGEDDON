--!strict
local Enemies = require("../src/shared/Config/Enemies")
local EnemyScaling = require("../src/shared/Util/EnemyScaling")

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue
	local S = Enemies.Scaling

	t:test("level 1 keeps base values", function()
		expectEqual(EnemyScaling.health(S, 40, 1), 40)
		local low, high = EnemyScaling.damage(S, 5, 8, 1)
		expectEqual(low, 5)
		expectEqual(high, 8)
	end)

	t:test("health × 1.10^(level-1), damage × 1.06^(level-1)", function()
		expectEqual(EnemyScaling.health(S, 40, 10), 94) -- 94.318
		local low, high = EnemyScaling.damage(S, 5, 8, 10)
		expectEqual(low, 8) -- 8.447
		expectEqual(high, 14) -- 13.516
	end)

	t:test("levels are clamped and invalid levels fall back to the minimum", function()
		expectEqual(EnemyScaling.clampLevel(S, 0), 1)
		expectEqual(EnemyScaling.clampLevel(S, 999), 255)
		expectEqual(EnemyScaling.clampLevel(S, 0 / 0), 1)
		expectEqual(EnemyScaling.clampLevel(S, "5"), 1)
		expectEqual(EnemyScaling.clampLevel(S, 12.7), 12)
	end)

	t:test("technical caps keep values finite", function()
		local health = EnemyScaling.health(S, 40, 255)
		expectEqual(health, S.MaxHealth)
		local low, high = EnemyScaling.damage(S, 5, 8, 255)
		expectTrue(low <= high and high <= S.MaxDamage)
		expectTrue(low == low and high == high)
	end)
end
