--!strict
-- P2.2: equipment stat aggregation and gameplay integration (functional subset).
local Fixtures = require("./InventoryFixtures")
local EquipmentStats = require("../src/shared/Inventory/EquipmentStats")
local Requirements = require("../src/shared/Inventory/Requirements")
local Loadout = require("../src/shared/Inventory/Loadout")
local CharacterStats = require("../src/shared/Util/CharacterStats")
local SkillResolver = require("../src/shared/Util/SkillResolver")
local ResourcePool = require("../src/shared/Util/ResourcePool")
local MovementMath = require("../src/shared/Util/MovementMath")
local Skills = require("../src/shared/Config/Skills")
local AttributesConfig = require("../src/shared/Config/Attributes")
local CharacterConfig = require("../src/shared/Config/Character")
local StatsConfig = require("../src/shared/Config/Items/Stats")

return function(t)
	local expectEqual, expectTrue, expectNear = t.expectEqual, t.expectTrue, t.expectNear
	local db, slots = Fixtures.db, Fixtures.items.EquipmentSlots
	local CONFIG = {
		Attributes = AttributesConfig,
		Character = CharacterConfig,
		ItemStats = StatsConfig,
		Inventory = Fixtures.config,
	}
	local near = expectNear
		or function(a: number, b: number, msg: string?)
			expectTrue(math.abs(a - b) < 1e-6, (msg or "") .. " expected " .. tostring(b) .. " got " .. tostring(a))
		end

	local function statsFor(equipment: { [string]: any }, level: number?, attributes: { [string]: number }?)
		local character = {
			level = level or 120,
			attributes = attributes or { strength = 100, dexterity = 100, intelligence = 100, vitality = 0 },
		}
		local ctx = { db = db, level = character.level, attributes = character.attributes }
		local active = Requirements.activeSet(ctx, slots, equipment)
		local summary = EquipmentStats.collect(db, slots, equipment, active)
		return CharacterStats.compute(CONFIG, character, summary.attributes, summary.totals), summary
	end

	t:test("no equipment: stats equal the Phase 1 calculation", function()
		local character =
			{ level = 120, attributes = { strength = 100, dexterity = 100, intelligence = 100, vitality = 0 } }
		local plain = CharacterStats.compute(CONFIG, character)
		local withNone = statsFor({})
		for _, key in { "maxLife", "maxMana", "lifeRegen", "manaRegen", "increasedSpellDamage" } do
			near((withNone :: any)[key], (plain :: any)[key], key)
		end
		expectEqual(withNone.movementSpeedMultiplier, 1)
	end)

	t:test("global life, mana and regeneration modifiers apply once", function()
		local belt = Fixtures.item("belt_rope", {
			prefixes = { { id = "MaxLife_T1", values = { 90 } } },
			suffixes = { { id = "LifeRegen_T1", values = { 12 } } },
		})
		local ring = Fixtures.item("ring_iron", {
			prefixes = { { id = "MaxMana_T1", values = { 70 } } },
			suffixes = { { id = "ManaRegen_T1", values = { 0.6 } } },
		})
		local base = statsFor({})
		local geared = statsFor({ Belt = belt, Ring1 = ring })
		local beltImplicitLife = 0
		for _, mod in require("../src/shared/Items/ItemCalc").contributions(db, belt) do
			if mod.stat == "maxLife" and mod.source == "Implicit" then
				beltImplicitLife += mod.value
			end
		end
		expectEqual(geared.maxLife, base.maxLife + 90 + beltImplicitLife)
		expectEqual(geared.maxMana - base.maxMana >= 70, true)
		near(geared.lifeRegen, base.lifeRegen + 12, "life regen")
		near(geared.manaRegen, base.manaRegen * 1.6, "mana regen rate")
	end)

	t:test("local weapon modifiers never become global character modifiers", function()
		local sword = Fixtures.item("sword_rusted", {
			prefixes = { { id = "LocalPhysicalPct_T1", values = { 1.2 } } },
			suffixes = {
				{ id = "LocalAttackSpeed_T1", values = { 0.2 } },
				{ id = "LocalCritChance_T1", values = { 0.3 } },
			},
		})
		local _, summary = statsFor({ MainHand = sword })
		expectEqual(summary.totals.physicalDamage, nil)
		expectEqual(summary.totals.attackSpeed, nil)
		expectEqual(summary.totals.critChance, nil, "local crit stays on the weapon")
		local geared = statsFor({ MainHand = sword })
		expectEqual(geared.increasedCritChance, 0)
		expectEqual(geared.increasedPhysicalAttackDamage, statsFor({}).increasedPhysicalAttackDamage)
	end)

	t:test("weapon physical damage never becomes spell damage", function()
		local maul =
			Fixtures.item("warhammer_maul", { prefixes = { { id = "LocalAddedPhysical_T1", values = { 20, 30 } } } })
		local stats = statsFor({ MainHand = maul })
		local plain = statsFor({})
		local resolvedPlain =
			SkillResolver.resolve(Skills.HolyBolt, CharacterStats.skillModifiers(plain :: any, Skills.HolyBolt) :: any)
		local resolvedGear =
			SkillResolver.resolve(Skills.HolyBolt, CharacterStats.skillModifiers(stats :: any, Skills.HolyBolt) :: any)
		expectEqual(resolvedGear.damageMin, resolvedPlain.damageMin)
		expectEqual(resolvedGear.increasedDamage, resolvedPlain.increasedDamage)
	end)

	t:test("spell damage, holy damage, crit and cast speed scale Holy Bolt and Flame of Judgment", function()
		local amulet = Fixtures.item("amulet_bone", {
			prefixes = { { id = "SpellDamagePct_T3", values = { 0.4 } } },
			suffixes = {
				{ id = "GlobalCritChance_T3", values = { 0.3 } },
				{ id = "CritMultiplier_T3", values = { 0.2 } },
			},
		})
		local ring = Fixtures.item("ring_iron", { suffixes = { { id = "CastSpeed_T3", values = { 0.15 } } } })
		local plain = statsFor({})
		local geared = statsFor({ Amulet = amulet, Ring1 = ring })
		local _, summary = statsFor({ Amulet = amulet, Ring1 = ring })
		local fromIntelligence = summary.attributes.intelligence
			* AttributesConfig.PerPoint.intelligence.increasedSpellDamage
		near(geared.increasedSpellDamage - plain.increasedSpellDamage, 0.4 + fromIntelligence, "spell damage")
		near(geared.increasedCritChance, 0.3, "crit")
		near(geared.addedCritMultiplier, 0.2, "crit multiplier")
		near(geared.increasedCastSpeed, 0.15, "cast speed")
		for _, skill in { Skills.HolyBolt, Skills.FlameOfJudgment } do
			local mods = CharacterStats.skillModifiers(geared :: any, skill)
			local r = SkillResolver.resolve(skill, mods :: any)
			near(r.increasedDamage, geared.increasedSpellDamage + geared.increasedHolyDamage, skill.id .. " damage")
			near(r.critChance, skill.critChance * 1.3, skill.id .. " crit chance")
			near(r.critMultiplier, skill.critMultiplier + 0.2, skill.id .. " crit multiplier")
			near(r.castInterval, skill.castTime / 1.15, skill.id .. " cast time")
			expectEqual(r.cooldown, skill.cooldown or 0, "cast speed never changes the cooldown")
		end
	end)

	t:test("holy damage modifiers only affect Holy skills", function()
		local fakeFire = table.clone(Skills.HolyBolt) :: any
		fakeFire.damage = { min = 10, max = 20, damageType = "Fire" }
		local mods =
			CharacterStats.skillModifiers({ increasedHolyDamage = 0.5, increasedSpellDamage = 0 } :: any, fakeFire)
		expectEqual(mods.increasedDamage, nil)
		local holy = CharacterStats.skillModifiers(
			{ increasedHolyDamage = 0.5, increasedSpellDamage = 0 } :: any,
			Skills.HolyBolt
		)
		near(holy.increasedDamage :: number, 0.5)
	end)

	t:test("attribute modifiers add bonus points (allAttributes to all four)", function()
		local amulet = Fixtures.item(
			"amulet_bone",
			{ suffixes = { { id = "AllAttributes_T1", values = { 20 } }, { id = "Intelligence_T1", values = { 30 } } } }
		)
		local _, summary = statsFor({ Amulet = amulet })
		local implicit = Requirements.attributeBonus(db, amulet).vitality - 20
		expectEqual(summary.attributes.intelligence, 50 + implicit)
		expectEqual(summary.attributes.vitality, 20 + implicit)
		local stats = statsFor({ Amulet = amulet })
		local plain = statsFor({})
		expectTrue(stats.increasedSpellDamage > plain.increasedSpellDamage, "intelligence scales spell damage")
		expectTrue(stats.maxLife > plain.maxLife, "vitality adds life")
	end)

	t:test("inactive items (requirements unmet) grant no stats", function()
		local plate = Fixtures.item("body_plate", { prefixes = { { id = "MaxLife_T1", values = { 90 } } } })
		local low = statsFor({ BodyArmour = plate }, 10)
		local plainLow = statsFor({}, 10)
		expectEqual(low.maxLife, plainLow.maxLife)
		local high = statsFor(
			{ BodyArmour = plate },
			100,
			{ strength = 200, dexterity = 0, intelligence = 0, vitality = 0 }
		)
		local plainHigh = statsFor({}, 100, { strength = 200, dexterity = 0, intelligence = 0, vitality = 0 })
		expectEqual(high.maxLife, plainHigh.maxLife + 90)
	end)

	t:test("repeated equip / unequip never accumulates bonuses", function()
		local state, ctx =
			Fixtures.state(),
			Fixtures.context(120, { strength = 100, dexterity = 100, intelligence = 100, vitality = 0 })
		local ring = Fixtures.item("ring_iron", { prefixes = { { id = "MaxLife_T1", values = { 90 } } } })
		state.inventory.slots[1] = ring
		local first
		for _ = 1, 25 do
			local _, index = Loadout.locate(state, ring.id)
			expectTrue(Loadout.equip(state, ctx, index, nil).ok, "equip")
			local stats = statsFor(state.equipment)
			first = first or stats.maxLife
			expectEqual(stats.maxLife, first, "same bonus every time")
			expectTrue(Loadout.unequip(state, ctx, "Ring1", nil).ok, "unequip")
			expectEqual(statsFor(state.equipment).maxLife, statsFor({}).maxLife, "bonus removed")
		end
	end)

	t:test("life and mana keep their absolute values when maxima change (no free healing)", function()
		local pool = ResourcePool.new(200, 100, true)
		ResourcePool.damage(pool, 150) -- 50 life left
		ResourcePool.spendMana(pool, 60) -- 40 mana left
		ResourcePool.setMax(pool, 300, 150) -- equip +life/+mana
		expectEqual(pool.health, 50, "no refill on equip")
		expectEqual(pool.mana, 40)
		ResourcePool.setMax(pool, 200, 100) -- unequip
		ResourcePool.setMax(pool, 300, 150) -- re-equip
		expectEqual(pool.health, 50, "re-equipping never heals")
		ResourcePool.setMax(pool, 30, 20) -- maxima below current values clamp
		expectEqual(pool.health, 30)
		expectEqual(pool.mana, 20)
		expectTrue(pool.alive, "a living character stays alive")
	end)

	t:test("resistances aggregate, elemental only for Fire/Cold/Lightning, capped at 75%", function()
		local ring = Fixtures.item("ring_iron", {
			suffixes = {
				{ id = "FireResistance_T1", values = { 35 } },
				{ id = "HolyResistance_T1", values = { 30 } },
			},
		})
		local ring2 = Fixtures.item("ring_iron", {
			suffixes = {
				{ id = "FireResistance_T1", values = { 35 } },
				{ id = "ChaosResistance_T1", values = { 30 } },
			},
		})
		local belt = Fixtures.item("belt_rope", { suffixes = { { id = "FireResistance_T1", values = { 35 } } } })
		local stats = statsFor({ Ring1 = ring, Ring2 = ring2, Belt = belt })
		expectEqual(stats.fireResistance, 75, "105 capped at 75")
		expectEqual(stats.holyResistance, 30)
		expectEqual(stats.chaosResistance, 30)
		expectEqual(stats.coldResistance, 0)
	end)

	t:test("movement speed multiplies walk speed, is clamped and widens the validator", function()
		local boots = Fixtures.item("boots_sandals", { prefixes = { { id = "MovementSpeed_T1", values = { 0.3 } } } })
		local stats = statsFor({ Boots = boots })
		near(stats.movementSpeedMultiplier, 1.3, "multiplier")
		local clamped = CharacterStats.compute(
			CONFIG,
			{ level = 1, attributes = {} },
			nil,
			{ movementSpeed = { flat = 0, increased = 5, more = 1 } }
		)
		expectEqual(clamped.movementSpeedMultiplier, Fixtures.config.MovementSpeedMultiplier.Max)
		-- A character moving at its full allowed speed with +30% is never corrected when the
		-- validator uses the resolved multiplier, but would be with the base parameters.
		local validation = require("../src/shared/Config/MovementValidation")
		local walk = 20 -- = Config/Movement.WalkSpeed (that module uses Roblox Enum and cannot load in Lune)
		local fast = MovementMath.paramsFor(walk, 1.3, validation)
		local base = MovementMath.paramsFor(walk, 1, validation)
		local speed = walk * 1.3 * validation.SpeedTolerance
		local fastBudget, baseBudget = MovementMath.newBudget(fast), MovementMath.newBudget(base)
		local corrected, baseCorrected = false, false
		for step = 1, 100 do
			local now = step * 0.1
			local ok, excess = MovementMath.check(fastBudget, speed * 0.1, 0.1, now, fast)
			if not ok and MovementMath.shouldCorrect(excess, fast) then
				corrected = true
			end
			local okBase, excessBase = MovementMath.check(baseBudget, speed * 0.1, 0.1, now, base)
			if not okBase and MovementMath.shouldCorrect(excessBase, base) then
				baseCorrected = true
			end
		end
		expectTrue(baseCorrected, "base parameters would correct this speed")
		expectTrue(not corrected, "legitimate faster movement accepted")
	end)
end
