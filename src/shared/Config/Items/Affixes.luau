--!strict
--[[
	Ordinary affix catalogue (P2.1 starter set). Documented in docs/ITEMIZATION_DESIGN.md
	(Affixes) and docs/BALANCE.md (Affix tiers). ALL ROLL RANGES, ITEM LEVELS AND WEIGHTS ARE
	[Preliminary] – representative values for testing weighted generation, not final balance.
	Pure data – validated by ItemDb.

	Family fields:
	  id          stable family id. Each tier's affix id is `<id>_T<tier>` (e.g. LocalPhysicalPct_T3).
	  kind        "Prefix" | "Suffix"
	  group       modifier group (default = id). Two affixes of the same group never coexist,
	              so two tiers of one family can never appear together.
	  conflicts   optional list of other groups this family may not appear with
	  text        display format; {1}, {2} … are the rolled stat values in `stats` order
	  name        magic item name part ("Heavy" Sword / Sword "of the Ember")
	  categories  allowed equipment categories (Config/Items/Items.Categories)
	  requireTags optional – the base must have at least one of these tags
	  excludeTags optional – the base must have none of these tags
	  modTags     modifier tags (filtering, future crafting and ailments)
	  stats       stat modifiers: { stat, op, scope = "Local" | "Global", precision }
	              Several stats = one multi-stat affix (e.g. added damage min + max, hybrids).
	  tiers       { tier (5 lowest … 1 highest; never 0), ilvl (minimum item level), weight,
	                rolls = one { min, max } per stat }

	Higher item level never removes lower tiers: every tier with ilvl <= item level stays in the
	pool with its own weight, so a high item level unlocks potential instead of guaranteeing it.
]]

export type StatSpec = { stat: string, op: string, scope: string, precision: number }
export type Tier = { tier: number, ilvl: number, weight: number, rolls: { { number } } }
export type Family = {
	id: string,
	kind: string,
	group: string?,
	conflicts: { string }?,
	text: string,
	name: string,
	categories: { string },
	requireTags: { string }?,
	excludeTags: { string }?,
	modTags: { string },
	stats: { StatSpec },
	tiers: { Tier },
}

local WEAPONS = { "OneHandWeapon", "TwoHandWeapon" }
local ARMOUR = { "Helmet", "BodyArmour", "Gloves", "Boots" }
local DEFENSIVE = { "Helmet", "BodyArmour", "Gloves", "Boots", "Shield" }
local JEWELLERY = { "Amulet", "Ring" }

local function join(...: { string }): { string }
	local list = {}
	for _, part in { ... } do
		for _, value in part do
			table.insert(list, value)
		end
	end
	return list
end

local function s(stat: string, op: string, scope: string, precision: number): StatSpec
	return { stat = stat, op = op, scope = scope, precision = precision }
end

local function t(tier: number, ilvl: number, weight: number, ...: { number }): Tier
	return { tier = tier, ilvl = ilvl, weight = weight, rolls = { ... } }
end

local Families: { Family } = {}
local function family(def: Family)
	table.insert(Families, def)
end

-- PREFIXES ===================================================================================

family({
	id = "LocalAddedPhysical",
	kind = "Prefix",
	text = "Adds {1} to {2} Physical Damage",
	name = "Glinting",
	categories = WEAPONS,
	modTags = { "Damage", "Physical", "Attack" },
	stats = { s("physicalDamageMin", "flat", "Local", 1), s("physicalDamageMax", "flat", "Local", 1) },
	tiers = {
		t(5, 1, 1000, { 1, 2 }, { 3, 5 }),
		t(4, 13, 800, { 3, 5 }, { 6, 9 }),
		t(3, 33, 500, { 6, 9 }, { 11, 16 }),
		t(2, 68, 200, { 10, 14 }, { 18, 25 }),
		t(1, 125, 50, { 15, 20 }, { 27, 36 }),
	},
})

family({
	id = "LocalPhysicalPct",
	kind = "Prefix",
	text = "{1}% increased Physical Damage",
	name = "Heavy",
	categories = WEAPONS,
	modTags = { "Damage", "Physical", "Attack" },
	stats = { s("physicalDamage", "increased", "Local", 0.01) },
	tiers = {
		t(5, 1, 1000, { 0.15, 0.24 }),
		t(4, 12, 800, { 0.25, 0.39 }),
		t(3, 30, 500, { 0.4, 0.64 }),
		t(2, 65, 200, { 0.65, 0.99 }),
		t(1, 135, 40, { 1.0, 1.39 }),
	},
})

-- Hybrid example: one affix, two related stats (local physical % + accuracy).
family({
	id = "LocalPhysicalAccuracy",
	kind = "Prefix",
	text = "{1}% increased Physical Damage\n+{2} to Accuracy Rating",
	name = "Squire's",
	categories = WEAPONS,
	modTags = { "Damage", "Physical", "Attack" },
	stats = { s("physicalDamage", "increased", "Local", 0.01), s("accuracy", "flat", "Global", 1) },
	tiers = {
		t(5, 1, 400, { 0.15, 0.19 }, { 16, 20 }),
		t(4, 20, 300, { 0.2, 0.24 }, { 21, 46 }),
		t(3, 40, 200, { 0.25, 0.34 }, { 47, 72 }),
		t(2, 75, 80, { 0.35, 0.44 }, { 73, 97 }),
	},
})

local function addedLocal(damageType: string, name: string, tiers: { Tier }, modTags: { string }, weightTags: any?)
	local key = string.lower(damageType)
	family({
		id = "LocalAdded" .. damageType,
		kind = "Prefix",
		text = "Adds {1} to {2} " .. damageType .. " Damage",
		name = name,
		categories = WEAPONS,
		requireTags = weightTags,
		modTags = modTags,
		stats = { s(key .. "DamageMin", "flat", "Local", 1), s(key .. "DamageMax", "flat", "Local", 1) },
		tiers = tiers,
	})
end

addedLocal("Fire", "Heated", {
	t(5, 2, 800, { 1, 2 }, { 3, 4 }),
	t(4, 14, 600, { 3, 5 }, { 7, 10 }),
	t(3, 32, 400, { 6, 9 }, { 13, 18 }),
	t(2, 62, 160, { 10, 14 }, { 20, 28 }),
	t(1, 110, 40, { 16, 22 }, { 32, 42 }),
}, { "Damage", "Elemental", "Fire", "Attack", "Ignite" })

addedLocal("Cold", "Frosted", {
	t(5, 2, 800, { 1, 2 }, { 3, 4 }),
	t(4, 14, 600, { 3, 4 }, { 6, 9 }),
	t(3, 32, 400, { 5, 8 }, { 11, 16 }),
	t(2, 62, 160, { 9, 12 }, { 18, 25 }),
	t(1, 110, 40, { 14, 19 }, { 28, 38 }),
}, { "Damage", "Elemental", "Cold", "Attack", "Chill", "Freeze" })

addedLocal("Lightning", "Humming", {
	t(5, 2, 800, { 1, 1 }, { 4, 6 }),
	t(4, 14, 600, { 1, 2 }, { 10, 14 }),
	t(3, 32, 400, { 1, 3 }, { 20, 28 }),
	t(2, 62, 160, { 2, 4 }, { 32, 44 }),
	t(1, 110, 40, { 3, 6 }, { 50, 64 }),
}, { "Damage", "Elemental", "Lightning", "Attack", "Shock" })

addedLocal("Holy", "Consecrated", {
	t(5, 5, 500, { 1, 2 }, { 3, 4 }),
	t(4, 18, 380, { 3, 5 }, { 6, 9 }),
	t(3, 38, 250, { 5, 8 }, { 11, 16 }),
	t(2, 70, 100, { 9, 13 }, { 18, 26 }),
	t(1, 120, 25, { 14, 20 }, { 28, 40 }),
}, { "Damage", "Holy", "Attack" })

addedLocal("Chaos", "Tainted", {
	t(5, 20, 250, { 2, 4 }, { 6, 9 }),
	t(4, 45, 150, { 5, 8 }, { 11, 16 }),
	t(3, 80, 60, { 9, 13 }, { 18, 26 }),
	t(2, 140, 15, { 14, 20 }, { 28, 40 }),
}, { "Damage", "Chaos", "Attack", "Poison" }, { "Melee", "Ranged" })

family({
	id = "SpellDamagePct",
	kind = "Prefix",
	text = "{1}% increased Spell Damage",
	name = "Apprentice's",
	categories = join(WEAPONS, { "Focus", "Amulet" }),
	requireTags = { "Caster", "Spell", "Amulet" },
	modTags = { "Damage", "Spell" },
	stats = { s("spellDamage", "increased", "Global", 0.01) },
	tiers = {
		t(5, 1, 1000, { 0.1, 0.19 }),
		t(4, 15, 800, { 0.2, 0.34 }),
		t(3, 35, 500, { 0.35, 0.54 }),
		t(2, 70, 200, { 0.55, 0.79 }),
		t(1, 140, 40, { 0.8, 1.09 }),
	},
})

family({
	id = "AddedPhysicalAttacks",
	kind = "Prefix",
	text = "Adds {1} to {2} Physical Damage to Attacks",
	name = "Barbed",
	categories = { "Ring", "Amulet", "Gloves", "Quiver" },
	modTags = { "Damage", "Physical", "Attack" },
	stats = { s("physicalDamageMin", "flat", "Global", 1), s("physicalDamageMax", "flat", "Global", 1) },
	tiers = {
		t(5, 3, 800, { 1, 1 }, { 2, 3 }),
		t(4, 18, 600, { 2, 3 }, { 4, 5 }),
		t(3, 40, 400, { 3, 4 }, { 6, 8 }),
		t(2, 78, 150, { 5, 6 }, { 9, 11 }),
		t(1, 130, 30, { 7, 8 }, { 12, 15 }),
	},
})

family({
	id = "MaxLife",
	kind = "Prefix",
	text = "+{1} to maximum Life",
	name = "Hale",
	categories = join(DEFENSIVE, { "Belt", "Amulet", "Ring" }),
	modTags = { "Life" },
	stats = { s("maxLife", "flat", "Global", 1) },
	tiers = {
		t(5, 1, 1000, { 10, 19 }),
		t(4, 18, 800, { 20, 34 }),
		t(3, 40, 600, { 35, 54 }),
		t(2, 75, 250, { 55, 79 }),
		t(1, 150, 50, { 80, 99 }),
	},
})

family({
	id = "MaxMana",
	kind = "Prefix",
	text = "+{1} to maximum Mana",
	name = "Azure",
	categories = { "Helmet", "BodyArmour", "Ring", "Amulet", "Focus", "OneHandWeapon", "TwoHandWeapon" },
	requireTags = { "Armour", "Accessory", "Caster" },
	modTags = { "Mana" },
	stats = { s("maxMana", "flat", "Global", 1) },
	tiers = {
		t(5, 1, 1000, { 10, 19 }),
		t(4, 15, 800, { 20, 34 }),
		t(3, 36, 500, { 35, 49 }),
		t(2, 70, 200, { 50, 64 }),
		t(1, 120, 50, { 65, 79 }),
	},
})

family({
	id = "LocalArmourFlat",
	kind = "Prefix",
	text = "+{1} to Armour",
	name = "Lacquered",
	categories = DEFENSIVE,
	requireTags = { "ArmourBase" },
	modTags = { "Defences" },
	stats = { s("armour", "flat", "Local", 1) },
	tiers = {
		t(5, 1, 1000, { 8, 20 }),
		t(4, 16, 800, { 21, 45 }),
		t(3, 36, 500, { 46, 90 }),
		t(2, 72, 200, { 91, 150 }),
		t(1, 130, 50, { 151, 220 }),
	},
})

family({
	id = "LocalArmourPct",
	kind = "Prefix",
	text = "{1}% increased Armour",
	name = "Reinforced",
	categories = DEFENSIVE,
	requireTags = { "ArmourBase" },
	modTags = { "Defences" },
	stats = { s("armour", "increased", "Local", 0.01) },
	tiers = {
		t(5, 3, 1000, { 0.15, 0.26 }),
		t(4, 18, 800, { 0.27, 0.42 }),
		t(3, 38, 500, { 0.43, 0.64 }),
		t(2, 72, 200, { 0.65, 0.91 }),
		t(1, 135, 40, { 0.92, 1.1 }),
	},
})

family({
	id = "LocalEvasionFlat",
	kind = "Prefix",
	text = "+{1} to Evasion Rating",
	name = "Agile",
	categories = DEFENSIVE,
	requireTags = { "EvasionBase" },
	modTags = { "Defences" },
	stats = { s("evasion", "flat", "Local", 1) },
	tiers = {
		t(5, 1, 1000, { 8, 20 }),
		t(4, 16, 800, { 21, 45 }),
		t(3, 36, 500, { 46, 90 }),
		t(2, 72, 200, { 91, 150 }),
		t(1, 130, 50, { 151, 220 }),
	},
})

family({
	id = "LocalEvasionPct",
	kind = "Prefix",
	text = "{1}% increased Evasion Rating",
	name = "Shade's",
	categories = DEFENSIVE,
	requireTags = { "EvasionBase" },
	modTags = { "Defences" },
	stats = { s("evasion", "increased", "Local", 0.01) },
	tiers = {
		t(5, 3, 1000, { 0.15, 0.26 }),
		t(4, 18, 800, { 0.27, 0.42 }),
		t(3, 38, 500, { 0.43, 0.64 }),
		t(2, 72, 200, { 0.65, 0.91 }),
		t(1, 135, 40, { 0.92, 1.1 }),
	},
})

family({
	id = "MovementSpeed",
	kind = "Prefix",
	text = "{1}% increased Movement Speed",
	name = "Runner's",
	categories = { "Boots" },
	modTags = { "Movement", "Speed" },
	stats = { s("movementSpeed", "increased", "Global", 0.01) },
	tiers = {
		t(5, 1, 1000, { 0.1, 0.1 }),
		t(4, 15, 800, { 0.15, 0.15 }),
		t(3, 40, 500, { 0.2, 0.2 }),
		t(2, 85, 150, { 0.25, 0.25 }),
		t(1, 160, 25, { 0.3, 0.3 }),
	},
})

-- SUFFIXES ===================================================================================

family({
	id = "LocalAttackSpeed",
	kind = "Suffix",
	text = "{1}% increased Attack Speed",
	name = "of Skill",
	categories = WEAPONS,
	modTags = { "Attack", "Speed" },
	stats = { s("attackSpeed", "increased", "Local", 0.01) },
	tiers = {
		t(5, 1, 1000, { 0.05, 0.07 }),
		t(4, 15, 800, { 0.08, 0.1 }),
		t(3, 35, 500, { 0.11, 0.13 }),
		t(2, 70, 200, { 0.14, 0.16 }),
		t(1, 120, 40, { 0.17, 0.2 }),
	},
})

family({
	id = "CastSpeed",
	kind = "Suffix",
	text = "{1}% increased Cast Speed",
	name = "of Talent",
	categories = join(WEAPONS, { "Focus", "Amulet", "Ring" }),
	requireTags = { "Caster", "Spell", "Accessory" },
	modTags = { "Spell", "Speed" },
	stats = { s("castSpeed", "increased", "Global", 0.01) },
	tiers = {
		t(5, 2, 1000, { 0.05, 0.08 }),
		t(4, 16, 800, { 0.09, 0.12 }),
		t(3, 36, 500, { 0.13, 0.16 }),
		t(2, 72, 200, { 0.17, 0.2 }),
		t(1, 125, 40, { 0.21, 0.26 }),
	},
})

family({
	id = "LocalCritChance",
	kind = "Suffix",
	text = "{1}% increased Critical Strike Chance",
	name = "of Needling",
	categories = WEAPONS,
	modTags = { "Critical", "Attack" },
	stats = { s("critChance", "increased", "Local", 0.01) },
	tiers = {
		t(5, 1, 1000, { 0.1, 0.14 }),
		t(4, 18, 800, { 0.15, 0.19 }),
		t(3, 38, 500, { 0.2, 0.24 }),
		t(2, 74, 200, { 0.25, 0.29 }),
		t(1, 128, 40, { 0.3, 0.38 }),
	},
})

family({
	id = "GlobalCritChance",
	kind = "Suffix",
	text = "{1}% increased Global Critical Strike Chance",
	name = "of Menace",
	categories = { "Amulet", "Focus", "Quiver" },
	modTags = { "Critical" },
	stats = { s("critChance", "increased", "Global", 0.01) },
	tiers = {
		t(5, 5, 1000, { 0.1, 0.19 }),
		t(4, 20, 800, { 0.2, 0.29 }),
		t(3, 42, 500, { 0.3, 0.39 }),
		t(2, 80, 200, { 0.4, 0.49 }),
		t(1, 140, 40, { 0.5, 0.6 }),
	},
})

family({
	id = "CritMultiplier",
	kind = "Suffix",
	text = "+{1}% to Critical Strike Multiplier",
	name = "of Ire",
	categories = join(WEAPONS, { "Amulet", "Gloves", "Quiver" }),
	modTags = { "Critical", "Damage" },
	stats = { s("critMultiplier", "flat", "Global", 0.01) },
	tiers = {
		t(5, 8, 1000, { 0.1, 0.14 }),
		t(4, 22, 800, { 0.15, 0.19 }),
		t(3, 45, 500, { 0.2, 0.24 }),
		t(2, 82, 200, { 0.25, 0.29 }),
		t(1, 150, 30, { 0.3, 0.38 }),
	},
})

family({
	id = "LifeRegen",
	kind = "Suffix",
	text = "Regenerate {1} Life per second",
	name = "of the Newt",
	categories = join(ARMOUR, { "Shield", "Belt", "Amulet", "Ring" }),
	modTags = { "Life" },
	stats = { s("lifeRegen", "flat", "Global", 0.1) },
	tiers = {
		t(5, 1, 1000, { 1, 2 }),
		t(4, 18, 800, { 2.1, 4 }),
		t(3, 38, 500, { 4.1, 7 }),
		t(2, 72, 200, { 7.1, 11 }),
		t(1, 130, 40, { 11.1, 16 }),
	},
})

family({
	id = "ManaRegen",
	kind = "Suffix",
	text = "{1}% increased Mana Regeneration Rate",
	name = "of Excitement",
	categories = { "Helmet", "Ring", "Amulet", "Focus", "OneHandWeapon", "TwoHandWeapon" },
	requireTags = { "Armour", "Accessory", "Caster" },
	modTags = { "Mana" },
	stats = { s("manaRegen", "increased", "Global", 0.01) },
	tiers = {
		t(5, 2, 1000, { 0.1, 0.19 }),
		t(4, 18, 800, { 0.2, 0.29 }),
		t(3, 38, 500, { 0.3, 0.44 }),
		t(2, 72, 200, { 0.45, 0.59 }),
		t(1, 125, 40, { 0.6, 0.75 }),
	},
})

local function attribute(statId: string, label: string, name: string)
	family({
		id = label,
		kind = "Suffix",
		text = "+{1} to " .. label,
		name = name,
		categories = join(WEAPONS, ARMOUR, { "Shield", "Focus", "Quiver", "Belt", "Amulet", "Ring" }),
		modTags = { "Attribute" },
		stats = { s(statId, "flat", "Global", 1) },
		tiers = {
			t(5, 1, 1000, { 8, 12 }),
			t(4, 11, 800, { 13, 17 }),
			t(3, 30, 500, { 18, 22 }),
			t(2, 60, 200, { 23, 27 }),
			t(1, 110, 50, { 28, 35 }),
		},
	})
end
attribute("strength", "Strength", "of the Brute")
attribute("dexterity", "Dexterity", "of the Fox")
attribute("intelligence", "Intelligence", "of the Pupil")

family({
	id = "AllAttributes",
	kind = "Suffix",
	text = "+{1} to all Attributes",
	name = "of the Seraph",
	categories = { "Amulet" },
	modTags = { "Attribute" },
	stats = { s("allAttributes", "flat", "Global", 1) },
	tiers = {
		t(5, 1, 400, { 1, 4 }),
		t(4, 20, 300, { 5, 8 }),
		t(3, 44, 200, { 9, 12 }),
		t(2, 80, 80, { 13, 16 }),
		t(1, 145, 15, { 17, 20 }),
	},
})

local function resistance(statId: string, label: string, name: string, tiers: { Tier }, tags: { string })
	family({
		id = label .. "Resistance",
		kind = "Suffix",
		text = "+{1}% to " .. label .. " Resistance",
		name = name,
		categories = join(DEFENSIVE, { "Belt", "Amulet", "Ring", "Quiver", "Focus" }),
		modTags = tags,
		stats = { s(statId, "flat", "Global", 1) },
		tiers = tiers,
	})
end

local ELEMENTAL_RES_TIERS = {
	t(5, 1, 1000, { 6, 11 }),
	t(4, 12, 800, { 12, 17 }),
	t(3, 30, 600, { 18, 23 }),
	t(2, 55, 300, { 24, 29 }),
	t(1, 90, 100, { 30, 35 }),
}
resistance("fireResistance", "Fire", "of the Whelpling", ELEMENTAL_RES_TIERS, { "Elemental", "Fire", "Resistance" })
resistance("coldResistance", "Cold", "of the Seal", ELEMENTAL_RES_TIERS, { "Elemental", "Cold", "Resistance" })
resistance(
	"lightningResistance",
	"Lightning",
	"of the Cloud",
	ELEMENTAL_RES_TIERS,
	{ "Elemental", "Lightning", "Resistance" }
)
resistance("holyResistance", "Holy", "of Sanctity", {
	t(5, 10, 600, { 5, 9 }),
	t(4, 28, 450, { 10, 15 }),
	t(3, 50, 300, { 16, 21 }),
	t(2, 85, 120, { 22, 27 }),
	t(1, 140, 30, { 28, 33 }),
}, { "Holy", "Resistance" })
resistance("chaosResistance", "Chaos", "of the Lost", {
	t(5, 16, 300, { 5, 10 }),
	t(4, 36, 220, { 11, 15 }),
	t(3, 60, 140, { 16, 20 }),
	t(2, 100, 50, { 21, 25 }),
	t(1, 165, 10, { 26, 30 }),
}, { "Chaos", "Resistance" })

family({
	id = "LifeOnHit",
	kind = "Suffix",
	text = "+{1} Life gained for each Enemy hit by Attacks",
	name = "of Rejuvenation",
	categories = join(WEAPONS, { "Ring", "Gloves", "Quiver" }),
	excludeTags = { "Caster" },
	modTags = { "Life", "Attack" },
	stats = { s("lifeOnHit", "flat", "Global", 1) },
	tiers = {
		t(5, 8, 600, { 2, 3 }),
		t(4, 24, 450, { 4, 6 }),
		t(3, 50, 300, { 7, 10 }),
		t(2, 90, 100, { 11, 14 }),
	},
})

family({
	id = "LocalBlock",
	kind = "Suffix",
	text = "+{1}% Chance to Block",
	name = "of the Wall",
	categories = { "Shield" },
	modTags = { "Defences" },
	stats = { s("blockChance", "flat", "Local", 1) },
	tiers = {
		t(5, 5, 800, { 1, 2 }),
		t(4, 30, 500, { 3, 4 }),
		t(3, 70, 200, { 5, 6 }),
	},
})

return Families
