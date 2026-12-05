--!strict
local Attributes = require("../src/shared/Config/Attributes")
local Character = require("../src/shared/Config/Character")
local Combat = require("../src/shared/Config/Combat")
local Skills = require("../src/shared/Config/Skills")
local CharacterStats = require("../src/shared/Util/CharacterStats")
local DamageMath = require("../src/shared/Util/DamageMath")
local SkillResolver = require("../src/shared/Util/SkillResolver")

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue
	local CONFIG = { Attributes = Attributes, Character = Character }

	local function near(a: number, b: number): boolean
		return math.abs(a - b) < 1e-9
	end

	local function stats(level: number, attributes: { [string]: number }): CharacterStats.Stats
		return CharacterStats.compute(CONFIG, { level = level, attributes = attributes })
	end

	local function resolveWith(skill: any, s: CharacterStats.Stats, extra: any?)
		local mods = SkillResolver.combine(extra, CharacterStats.skillModifiers(s :: any, skill) :: any)
		return SkillResolver.resolve(skill, mods, Combat.MaxResolvedTargets)
	end

	t:test("level 1 base stats", function()
		local s = stats(1, {})
		expectEqual(s.maxLife, 100)
		expectEqual(s.maxMana, 100)
		expectEqual(s.lifeRegen, 1)
		expectEqual(s.manaRegen, 5)
		expectEqual(s.increasedSpellDamage, 0)
		expectEqual(s.increasedPhysicalAttackDamage, 0)
		expectEqual(s.increasedAttackSpeed, 0)
	end)

	t:test("per level: +2 life, +1 mana", function()
		local s = stats(11, {})
		expectEqual(s.maxLife, 120)
		expectEqual(s.maxMana, 110)
		local top = stats(255, {})
		expectEqual(top.maxLife, 100 + 2 * 254)
		expectEqual(top.maxMana, 100 + 254)
	end)

	t:test("attribute bonuses per point", function()
		local s = stats(1, { strength = 10, dexterity = 10, intelligence = 10, vitality = 10 })
		expectTrue(near(s.increasedPhysicalAttackDamage, 0.05))
		expectTrue(near(s.increasedAttackSpeed, 0.015))
		expectTrue(near(s.increasedSpellDamage, 0.05))
		expectEqual(s.maxMana, 110)
		expectEqual(s.maxLife, 130)
		expectTrue(near(s.lifeRegen, 1.2))
		expectEqual(s.manaRegen, 5)
	end)

	t:test("equipment attributes are kept separate but add up", function()
		local s = CharacterStats.compute(CONFIG, { level = 1, attributes = { vitality = 5 } }, { vitality = 5 })
		expectEqual(s.maxLife, 130)
	end)

	t:test("Intelligence scales Holy Bolt: 200 Int = 100% increased doubles 20 to 40", function()
		local s = stats(1, { intelligence = 200 })
		expectTrue(near(s.increasedSpellDamage, 1))
		local r = resolveWith(Skills.HolyBolt, s)
		expectTrue(near(r.increasedDamage, 1))
		expectTrue(near(DamageMath.applyModifiers(20, r.increasedDamage, r.moreDamage), 40))
	end)

	t:test("Intelligence scales Flame of Judgment once; splash derives from the strike", function()
		local s = stats(1, { intelligence = 200 })
		local r = resolveWith(Skills.FlameOfJudgment, s)
		expectTrue(near(r.increasedDamage, 1), "applied exactly once")
		local beam = DamageMath.applyModifiers(50, r.increasedDamage, r.moreDamage)
		expectTrue(near(beam, 100))
		-- Splash is a fraction of the final beam damage: no second spell-damage multiplier.
		expectEqual(SkillResolver.splashDamage(beam, r.splashFraction), 30)
	end)

	t:test("stat modifiers stack additively with other increased sources", function()
		local s = stats(1, { intelligence = 100 }) -- 50%
		local r = resolveWith(Skills.FlameOfJudgment, s, { increasedDamage = 0.5 })
		expectTrue(near(r.increasedDamage, 1))
	end)

	t:test("Strength and Dexterity never affect Holy spells", function()
		local s = stats(1, { strength = 500, dexterity = 500 })
		for _, skill in { Skills.HolyBolt, Skills.FlameOfJudgment } do
			local base = SkillResolver.resolve(skill, nil, Combat.MaxResolvedTargets)
			local r = resolveWith(skill, s)
			expectEqual(r.increasedDamage, 0, skill.id)
			expectEqual(r.castInterval, base.castInterval, skill.id .. " cast speed unchanged")
		end
	end)

	t:test("attack-tagged physical skills get physical damage and attack speed", function()
		local fakeAttack = {
			id = "TestSlash",
			tags = { "Attack", "Melee" },
			castTime = 1,
			cooldown = 0,
			manaCost = 0,
			critChance = 0,
			critMultiplier = 1.5,
			damage = { min = 10, max = 10, damageType = "Physical" },
		}
		local s = stats(1, { strength = 100, dexterity = 100, intelligence = 100 })
		local r = resolveWith(fakeAttack, s)
		expectTrue(near(r.increasedDamage, 0.5), "strength only, never spell damage")
		expectTrue(near(r.castInterval, 1 / 1.15), "dexterity attack speed")
	end)
end
