--!strict
--[[
	Item base definitions (P2.1). Documented in docs/ITEMIZATION_DESIGN.md (Bases) and
	docs/BALANCE.md (Item bases). ALL NUMBERS [Preliminary] – representative, not balanced.
	Pure data – validated by ItemDb (unit tests fail on any invalid entry).

	Fields (ItemDb fills category, slots and hands from Config/Items/Items.Types):
	  id            stable identifier (never the display name; never reuse or rename)
	  name          display name
	  type          equipment type (Items.Types)
	  level         required character level
	  str/dex/int   required Strength / Dexterity / Intelligence
	  minItemLevel  lowest item level that can generate this base
	  weight        base spawn weight among eligible bases
	  damage        weapon base damage per damage type { [type] = { min, max } }
	  attacksPerSecond, critChance (fraction)  weapon base values
	  armour, evasion, blockChance (points)     defensive base values
	  implicits     implicit modifiers (do not use prefix/suffix capacity)
	  tags          base tags used by affix eligibility
	  visual        asset references (empty until real assets exist – never invented ids):
	                icon, worldModel, equippedModel, attachment, material, animation

	Stages (by required level): early campaign 1–15, mid 15–35, late 35–60,
	early endgame 60–120, advanced endgame 120+.
]]

export type StatRoll = {
	stat: string,
	op: string,
	scope: string,
	min: number,
	max: number,
	precision: number,
}

export type Implicit = { id: string, text: string, stats: { StatRoll } }

local function roll(stat: string, op: string, scope: string, min: number, max: number, precision: number): StatRoll
	return { stat = stat, op = op, scope = scope, min = min, max = max, precision = precision }
end

local function implicit(id: string, text: string, ...: StatRoll): Implicit
	return { id = id, text = text, stats = { ... } }
end

local function visual(): { [string]: any }
	-- Placeholder: no uploaded assets yet. Fill with real rbxassetid:// references later.
	return { icon = "", worldModel = nil, equippedModel = nil, attachment = nil }
end

local function weapon(
	id: string,
	name: string,
	typeId: string,
	level: number,
	reqs: { number },
	minItemLevel: number,
	physical: { number },
	aps: number,
	crit: number,
	tags: { string },
	implicits: { Implicit }?,
	weight: number?
): { [string]: any }
	return {
		id = id,
		name = name,
		type = typeId,
		level = level,
		str = reqs[1],
		dex = reqs[2],
		int = reqs[3],
		minItemLevel = minItemLevel,
		weight = weight or 100,
		damage = { Physical = physical },
		attacksPerSecond = aps,
		critChance = crit,
		implicits = implicits or {},
		tags = tags,
		visual = visual(),
	}
end

local function gear(
	id: string,
	name: string,
	typeId: string,
	level: number,
	reqs: { number },
	minItemLevel: number,
	defences: { [string]: number },
	tags: { string },
	implicits: { Implicit }?,
	weight: number?
): { [string]: any }
	return {
		id = id,
		name = name,
		type = typeId,
		level = level,
		str = reqs[1],
		dex = reqs[2],
		int = reqs[3],
		minItemLevel = minItemLevel,
		weight = weight or 100,
		armour = defences.armour,
		evasion = defences.evasion,
		blockChance = defences.blockChance,
		implicits = implicits or {},
		tags = tags,
		visual = visual(),
	}
end

local MELEE = { "Weapon", "Melee", "Attack" }
local CASTER = { "Weapon", "Caster", "Spell", "Attack" }
local RANGED = { "Weapon", "Ranged", "Attack" }

local function tags(base: { string }, ...: string): { string }
	local list = table.clone(base)
	for _, tag in { ... } do
		table.insert(list, tag)
	end
	return list
end

local Bases = {
	-- One-handed weapons ---------------------------------------------------------------------
	weapon("sword_rusted", "Rusted Sword", "Sword", 1, { 8, 8, 0 }, 1, { 4, 9 }, 1.45, 0.05, tags(MELEE, "OneHand")),
	weapon("axe_hatchet", "Iron Hatchet", "Axe", 4, { 14, 6, 0 }, 3, { 6, 12 }, 1.3, 0.05, tags(MELEE, "OneHand")),
	weapon(
		"axe_infernal",
		"Infernal Cleaver",
		"Axe",
		58,
		{ 90, 40, 0 },
		55,
		{ 30, 62 },
		1.25,
		0.05,
		tags(MELEE, "OneHand"),
		{
			implicit(
				"fire",
				"Adds {1} to {2} Fire Damage",
				roll("fireDamageMin", "flat", "Local", 4, 6, 1),
				roll("fireDamageMax", "flat", "Local", 9, 12, 1)
			),
		}
	),
	weapon("mace_templar", "Templar Mace", "Mace", 45, { 80, 0, 0 }, 42, { 26, 42 }, 1.3, 0.05, tags(MELEE, "OneHand")),
	weapon(
		"dagger_glass",
		"Glass Shank",
		"Dagger",
		3,
		{ 0, 12, 8 },
		2,
		{ 3, 12 },
		1.5,
		0.065,
		tags(MELEE, "OneHand"),
		{
			implicit(
				"crit",
				"{1}% increased Critical Strike Chance",
				roll("critChance", "increased", "Global", 0.2, 0.3, 0.01)
			),
		}
	),
	weapon(
		"dagger_obsidian",
		"Obsidian Fang",
		"Dagger",
		64,
		{ 0, 80, 60 },
		60,
		{ 14, 56 },
		1.5,
		0.07,
		tags(MELEE, "OneHand"),
		{
			implicit(
				"crit",
				"{1}% increased Critical Strike Chance",
				roll("critChance", "increased", "Global", 0.3, 0.4, 0.01)
			),
		}
	),
	weapon(
		"claw_bone",
		"Bone Claw",
		"Claw",
		5,
		{ 0, 14, 8 },
		4,
		{ 4, 10 },
		1.6,
		0.06,
		tags(MELEE, "OneHand"),
		{ implicit("loh", "+{1} Life gained for each Enemy hit", roll("lifeOnHit", "flat", "Global", 2, 4, 1)) }
	),
	weapon(
		"claw_hellhound",
		"Hellhound Talon",
		"Claw",
		52,
		{ 0, 76, 50 },
		50,
		{ 18, 40 },
		1.6,
		0.063,
		tags(MELEE, "OneHand"),
		{ implicit("loh", "+{1} Life gained for each Enemy hit", roll("lifeOnHit", "flat", "Global", 14, 20, 1)) }
	),
	weapon("wand_ash", "Ashwood Wand", "Wand", 2, { 0, 0, 14 }, 1, { 3, 6 }, 1.4, 0.07, tags(CASTER, "OneHand"), {
		implicit("spell", "{1}% increased Spell Damage", roll("spellDamage", "increased", "Global", 0.08, 0.12, 0.01)),
	}),
	weapon(
		"wand_seraphic",
		"Seraphic Wand",
		"Wand",
		70,
		{ 0, 0, 120 },
		66,
		{ 12, 22 },
		1.4,
		0.08,
		tags(CASTER, "OneHand"),
		{
			implicit(
				"spell",
				"{1}% increased Spell Damage",
				roll("spellDamage", "increased", "Global", 0.25, 0.3, 0.01)
			),
		}
	),
	weapon(
		"sceptre_acolyte",
		"Acolyte Sceptre",
		"Sceptre",
		6,
		{ 10, 0, 10 },
		5,
		{ 6, 10 },
		1.25,
		0.06,
		tags(CASTER, "OneHand"),
		{ implicit("holy", "{1}% increased Holy Damage", roll("holyDamage", "increased", "Global", 0.1, 0.14, 0.01)) }
	),
	weapon(
		"sceptre_archon",
		"Archon Sceptre",
		"Sceptre",
		95,
		{ 100, 0, 100 },
		92,
		{ 38, 62 },
		1.25,
		0.07,
		tags(CASTER, "OneHand"),
		{ implicit("holy", "{1}% increased Holy Damage", roll("holyDamage", "increased", "Global", 0.3, 0.4, 0.01)) }
	),

	-- Two-handed weapons ---------------------------------------------------------------------
	weapon(
		"greatsword_worn",
		"Worn Greatsword",
		"Greatsword",
		4,
		{ 14, 10, 0 },
		3,
		{ 10, 22 },
		1.3,
		0.05,
		tags(MELEE, "TwoHand")
	),
	weapon(
		"greatsword_celestial",
		"Celestial Greatsword",
		"Greatsword",
		85,
		{ 130, 110, 0 },
		80,
		{ 70, 130 },
		1.35,
		0.05,
		tags(MELEE, "TwoHand"),
		{ implicit("acc", "+{1} to Accuracy Rating", roll("accuracy", "flat", "Global", 350, 450, 1)) }
	),
	weapon(
		"greataxe_reaver",
		"Reaver Greataxe",
		"Greataxe",
		30,
		{ 60, 30, 0 },
		28,
		{ 32, 60 },
		1.2,
		0.05,
		tags(MELEE, "TwoHand")
	),
	weapon(
		"warhammer_maul",
		"Stone Maul",
		"Warhammer",
		8,
		{ 24, 0, 0 },
		6,
		{ 14, 28 },
		1.1,
		0.05,
		tags(MELEE, "TwoHand")
	),
	weapon(
		"warhammer_abyssal",
		"Abyssal Warhammer",
		"Warhammer",
		140,
		{ 220, 0, 0 },
		130,
		{ 110, 190 },
		1.1,
		0.05,
		tags(MELEE, "TwoHand"),
		{
			implicit(
				"phys",
				"{1}% increased Physical Damage",
				roll("physicalDamage", "increased", "Local", 0.15, 0.2, 0.01)
			),
		}
	),
	weapon(
		"staff_pilgrim",
		"Pilgrim Staff",
		"Staff",
		1,
		{ 6, 0, 10 },
		1,
		{ 6, 14 },
		1.2,
		0.06,
		tags(CASTER, "TwoHand"),
		{
			implicit(
				"spell",
				"{1}% increased Spell Damage",
				roll("spellDamage", "increased", "Global", 0.12, 0.16, 0.01)
			),
		}
	),
	weapon(
		"staff_seraphim",
		"Staff of the Seraphim",
		"Staff",
		110,
		{ 60, 0, 180 },
		100,
		{ 40, 80 },
		1.2,
		0.07,
		tags(CASTER, "TwoHand"),
		{ implicit("spell", "{1}% increased Spell Damage", roll("spellDamage", "increased", "Global", 0.4, 0.5, 0.01)) }
	),
	weapon("bow_short", "Short Bow", "Bow", 1, { 0, 12, 0 }, 1, { 4, 12 }, 1.5, 0.05, tags(RANGED, "TwoHand")),
	weapon(
		"bow_sunfire",
		"Sunfire Longbow",
		"Bow",
		66,
		{ 0, 120, 0 },
		62,
		{ 28, 80 },
		1.4,
		0.06,
		tags(RANGED, "TwoHand"),
		{
			implicit(
				"crit",
				"{1}% increased Critical Strike Chance",
				roll("critChance", "increased", "Global", 0.15, 0.25, 0.01)
			),
		}
	),

	-- Off-hands ------------------------------------------------------------------------------
	gear(
		"shield_buckler",
		"Wooden Buckler",
		"Shield",
		1,
		{ 6, 6, 0 },
		1,
		{ armour = 12, evasion = 8, blockChance = 20 },
		{
			"OffHand",
			"Shield",
			"ArmourBase",
			"EvasionBase",
		}
	),
	gear(
		"shield_aegis",
		"Seraphic Aegis",
		"Shield",
		90,
		{ 140, 0, 60 },
		85,
		{ armour = 220, blockChance = 26 },
		{ "OffHand", "Shield", "ArmourBase" },
		{
			implicit(
				"eleres",
				"+{1}% to all Elemental Resistances",
				roll("allElementalResistance", "flat", "Global", 8, 12, 1)
			),
		}
	),
	gear("focus_votive", "Votive Focus", "Focus", 3, { 0, 0, 12 }, 2, {}, { "OffHand", "Focus", "Caster", "Spell" }, {
		implicit("spell", "{1}% increased Spell Damage", roll("spellDamage", "increased", "Global", 0.08, 0.12, 0.01)),
	}),
	gear("focus_halo", "Halo Focus", "Focus", 75, { 0, 0, 130 }, 70, {}, { "OffHand", "Focus", "Caster", "Spell" }, {
		implicit(
			"spellcast",
			"{1}% increased Spell Damage, {2}% increased Cast Speed",
			roll("spellDamage", "increased", "Global", 0.18, 0.24, 0.01),
			roll("castSpeed", "increased", "Global", 0.04, 0.06, 0.01)
		),
	}),
	gear("quiver_hide", "Hide Quiver", "Quiver", 2, { 0, 10, 0 }, 1, {}, { "OffHand", "Quiver", "Attack" }, {
		implicit(
			"phys",
			"Adds {1} to {2} Physical Damage to Attacks",
			roll("physicalDamageMin", "flat", "Global", 1, 2, 1),
			roll("physicalDamageMax", "flat", "Global", 3, 4, 1)
		),
	}),

	-- Armour ---------------------------------------------------------------------------------
	gear("helmet_cap", "Leather Cap", "Helmet", 1, { 0, 6, 0 }, 1, { evasion = 15 }, { "Armour", "EvasionBase" }),
	gear(
		"helmet_crusader",
		"Crusader Helm",
		"Helmet",
		48,
		{ 80, 0, 0 },
		45,
		{ armour = 160 },
		{ "Armour", "ArmourBase" }
	),
	gear(
		"body_robe",
		"Novice Robe",
		"BodyArmour",
		1,
		{ 0, 0, 8 },
		1,
		{ evasion = 10 },
		{ "Armour", "EvasionBase" },
		{ implicit("mana", "+{1} to maximum Mana", roll("maxMana", "flat", "Global", 10, 15, 1)) }
	),
	gear(
		"body_plate",
		"Seraph Plate",
		"BodyArmour",
		68,
		{ 140, 0, 0 },
		64,
		{ armour = 480 },
		{ "Armour", "ArmourBase" }
	),
	gear(
		"body_carapace",
		"Abyssal Carapace",
		"BodyArmour",
		160,
		{ 150, 150, 0 },
		150,
		{ armour = 520, evasion = 520 },
		{ "Armour", "ArmourBase", "EvasionBase" },
		nil,
		60
	),
	gear("gloves_wraps", "Cloth Wraps", "Gloves", 1, { 0, 6, 0 }, 1, { evasion = 8 }, { "Armour", "EvasionBase" }),
	gear(
		"gloves_gauntlets",
		"Templar Gauntlets",
		"Gloves",
		55,
		{ 90, 0, 0 },
		52,
		{ armour = 110 },
		{ "Armour", "ArmourBase" }
	),
	gear("boots_sandals", "Pilgrim Sandals", "Boots", 1, { 0, 6, 0 }, 1, { evasion = 10 }, { "Armour", "EvasionBase" }),
	gear(
		"boots_greaves",
		"Infernal Greaves",
		"Boots",
		62,
		{ 60, 60, 0 },
		58,
		{ armour = 90, evasion = 90 },
		{ "Armour", "ArmourBase", "EvasionBase" }
	),

	-- Accessories ----------------------------------------------------------------------------
	gear(
		"belt_rope",
		"Rope Belt",
		"Belt",
		1,
		{ 0, 0, 0 },
		1,
		{},
		{ "Accessory", "Belt" },
		{ implicit("life", "+{1} to maximum Life", roll("maxLife", "flat", "Global", 10, 20, 1)) }
	),
	gear(
		"belt_chain",
		"Gatekeeper's Chain",
		"Belt",
		70,
		{ 0, 0, 0 },
		65,
		{},
		{ "Accessory", "Belt" },
		{ implicit("armour", "+{1} to Armour", roll("armour", "flat", "Global", 200, 260, 1)) }
	),
	gear(
		"amulet_bone",
		"Bone Amulet",
		"Amulet",
		1,
		{ 0, 0, 0 },
		1,
		{},
		{ "Accessory", "Amulet" },
		{ implicit("attr", "+{1} to all Attributes", roll("allAttributes", "flat", "Global", 6, 10, 1)) }
	),
	gear("ring_iron", "Iron Ring", "Ring", 1, { 0, 0, 0 }, 1, {}, { "Accessory", "Ring" }, {
		implicit(
			"phys",
			"Adds {1} to {2} Physical Damage to Attacks",
			roll("physicalDamageMin", "flat", "Global", 1, 1, 1),
			roll("physicalDamageMax", "flat", "Global", 3, 4, 1)
		),
	}),
	gear(
		"ring_ruby",
		"Ruby Ring",
		"Ring",
		12,
		{ 0, 0, 0 },
		10,
		{},
		{ "Accessory", "Ring" },
		{ implicit("fireres", "+{1}% to Fire Resistance", roll("fireResistance", "flat", "Global", 20, 30, 1)) }
	),
}

return Bases
