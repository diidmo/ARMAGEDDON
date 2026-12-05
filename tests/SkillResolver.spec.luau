--!strict
local SkillResolver = require("../src/shared/Util/SkillResolver")
local Skills = require("../src/shared/Config/Skills")
local CastMath = require("../src/shared/Util/CastMath")

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue

	local function near(a: number, b: number, tolerance: number?): boolean
		return math.abs(a - b) <= (tolerance or 1e-9)
	end

	t:test("Flame of Judgment matches the approved M5 base values", function()
		local fj = Skills.FlameOfJudgment
		local ok, reason = CastMath.validateSkill(fj)
		expectTrue(ok, tostring(reason))
		expectEqual(fj.damage.min, 45)
		expectEqual(fj.damage.max, 65)
		expectEqual(fj.damage.damageType, "Holy")
		expectEqual(fj.manaCost, 20)
		expectEqual(fj.cooldown, 2)
		expectEqual(fj.critChance, 0.05)
		expectEqual(fj.critMultiplier, 1.5)
		local beam = fj.beam :: any
		expectEqual(beam.targetCount, 1)
		expectEqual(beam.additionalTargets, 0)
		expectEqual(beam.range, 60)
		expectEqual(beam.splashPercent, 30)
		expectEqual(beam.splashRadius, 8)
		expectEqual(beam.impactDelay, 0.25)
		expectEqual(fj.projectile, nil)
	end)

	t:test("resolve without modifiers returns base values", function()
		local r = SkillResolver.resolve(Skills.FlameOfJudgment, nil, 20)
		expectEqual(r.targetCount, 1)
		expectEqual(r.range, 60)
		expectTrue(near(r.splashFraction, 0.3))
		expectEqual(r.splashRadius, 8)
		expectEqual(r.manaCost, 20)
		expectEqual(r.cooldown, 2)
		expectEqual(r.reuseInterval, 2, "cooldown dominates the 0.25 s cast time")
		local bolt = SkillResolver.resolve(Skills.HolyBolt, nil, 20)
		expectEqual(bolt.manaCost, 0)
		expectEqual(bolt.reuseInterval, 0.5)
		expectEqual(bolt.targetCount, 0, "non-beam skills have no beam targets")
	end)

	t:test("additional targets: resolved = base + additional, clamped by the technical cap", function()
		local fj = Skills.FlameOfJudgment
		expectEqual(SkillResolver.resolve(fj, { additionalTargets = 2 }, 20).targetCount, 3)
		expectEqual(SkillResolver.resolve(fj, { additionalTargets = 5 }, 20).targetCount, 6)
		expectEqual(SkillResolver.resolve(fj, { additionalTargets = 500 }, 20).targetCount, 20)
		expectEqual(SkillResolver.resolve(fj, { additionalTargets = -5 }, 20).targetCount, 1, "never below 1")
	end)

	t:test("increased area scales area, not radius (sqrt rule); range unchanged", function()
		expectTrue(near(SkillResolver.areaRadius(8, 1), 8 * math.sqrt(2)))
		expectTrue(near(SkillResolver.areaRadius(8, 1), 11.3137, 1e-3))
		expectTrue(near(SkillResolver.areaRadius(8, 3), 16), "300% increased = 4x area = 2x radius")
		expectEqual(SkillResolver.areaRadius(8, 0), 8)
		local r = SkillResolver.resolve(Skills.FlameOfJudgment, { increasedAreaOfEffect = 1 }, 20)
		local baseArea = math.pi * 8 * 8
		expectTrue(near(math.pi * r.splashRadius ^ 2, baseArea * 2, 1e-6), "area doubled")
		expectEqual(r.range, 60, "AoE does not change targeting range")
	end)

	t:test("splash percent: additive points vs increased are distinct", function()
		local fj = Skills.FlameOfJudgment
		expectTrue(near(SkillResolver.resolve(fj, { splashDamagePoints = 20 }, 20).splashFraction, 0.5))
		expectTrue(near(SkillResolver.resolve(fj, { splashDamagePoints = 30 }, 20).splashFraction, 0.6))
		expectTrue(near(SkillResolver.resolve(fj, { increasedSplashDamage = 0.5 }, 20).splashFraction, 0.45))
		expectTrue(
			near(
				SkillResolver.resolve(fj, { splashDamagePoints = 20, increasedSplashDamage = 0.5 }, 20).splashFraction,
				0.75
			),
			"(30 + 20) x 1.5 = 75%"
		)
	end)

	t:test("splash damage from the beam's damage (example: 60 -> 18)", function()
		expectEqual(SkillResolver.splashDamage(60, 0.3), 18)
		expectEqual(SkillResolver.splashDamage(50, 0.3), 15)
		expectEqual(SkillResolver.splashDamage(47, 0.3), 14) -- 14.1 rounds to 14
		expectEqual(SkillResolver.splashDamage(98, 0.3), 29) -- crit 65 x 1.5 = 98 -> 29
		expectEqual(SkillResolver.splashDamage(60, 0.6), 36)
		expectEqual(SkillResolver.splashDamage(60, 0), 0)
	end)

	t:test("damage modifiers pass through; base definitions are never mutated", function()
		local fj = Skills.FlameOfJudgment
		local more = { 0.2 }
		local r = SkillResolver.resolve(fj, { increasedDamage = 0.5, moreDamage = more }, 20)
		expectEqual(r.increasedDamage, 0.5)
		expectEqual(r.moreDamage[1], 0.2)
		more[1] = 9
		expectEqual(r.moreDamage[1], 0.2, "resolved copy is independent")
		expectEqual((fj.beam :: any).additionalTargets, 0)
		expectEqual(fj.damage.min, 45)
	end)
end
