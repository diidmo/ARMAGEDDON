--!strict
--[[
	Item stat identifiers, damage types, ailment tags and modifier operations (P2.1).
	Documented in docs/ITEMIZATION_DESIGN.md (Stat architecture) and docs/BALANCE.md.
	Pure data (no Roblox types) – unit-tested with Lune.

	status (P2.2 – mirrors Inventory/EquipmentStats.Functional / DisplayOnly, unit-tested):
	  "Active"   – a GLOBAL item modifier of this stat has a gameplay effect when equipped.
	  "Display"  – aggregated and shown (resistances), no gameplay effect yet.
	  "Reserved" – identifier exists for items and future systems; no gameplay effect yet.
	LOCAL modifiers (weapon damage, local attack speed / crit, armour / evasion / block on the
	piece) only change the item's own stats, whatever the status.
	display:
	  "flat"    – shown as a number (+12)
	  "percent" – stored as a fraction (0.15) and shown as 15%
	  "points"  – stored as percentage points (25 = 25%), e.g. resistances and block chance

	ARMAGEDDON has no Energy Shield; Life is the primary health resource. There is no Physical
	Resistance stat: physical mitigation is Armour.
]]

export type StatDef = {
	label: string,
	display: string,
	status: string,
	group: string,
	localTarget: string?, -- set when the stat can be a LOCAL item modifier (see ItemCalc)
}

local DamageTypes = table.freeze({ "Physical", "Fire", "Cold", "Lightning", "Holy", "Chaos" })

-- Elemental = Fire, Cold, Lightning. Holy and Chaos are separate (not elemental).
local ElementalTypes = table.freeze({ "Fire", "Cold", "Lightning" })

-- Future ailments (not implemented). Poison is an ailment, not a damage type.
local Ailments = table.freeze({
	Poison = table.freeze({ "Physical", "Chaos" }),
	Bleed = table.freeze({ "Physical" }),
	Ignite = table.freeze({ "Fire" }),
	Chill = table.freeze({ "Cold" }),
	Freeze = table.freeze({ "Cold" }),
	Shock = table.freeze({ "Lightning" }),
})

-- "reduced" and "less" are normalised to negative "increased" / "more" by ModifierMath.
local Operations = table.freeze({ "flat", "increased", "reduced", "more", "less" })

local Defs: { [string]: StatDef } = {}

local function stat(id: string, label: string, display: string, status: string, group: string, localTarget: string?)
	assert(Defs[id] == nil, "duplicate stat " .. id)
	Defs[id] = table.freeze({
		label = label,
		display = display,
		status = status,
		group = group,
		localTarget = localTarget,
	})
end

-- Damage: per damage type a flat min/max pair and an increased stat.
for _, damageType in DamageTypes do
	local key = string.lower(damageType)
	stat(key .. "DamageMin", damageType .. " Damage (min)", "flat", "Reserved", "Offence", "damage")
	stat(key .. "DamageMax", damageType .. " Damage (max)", "flat", "Reserved", "Offence", "damage")
	stat(
		key .. "Damage",
		damageType .. " Damage",
		"percent",
		-- P2.2: global increased Holy damage scales the Archangel's Holy skills
		if damageType == "Holy" then "Active" else "Reserved",
		"Offence",
		"damage"
	)
end
stat("elementalDamage", "Elemental Damage", "percent", "Reserved", "Offence")
stat("spellDamage", "Spell Damage", "percent", "Active", "Offence")
stat("attackSpeed", "Attack Speed", "percent", "Reserved", "Offence", "attackSpeed")
stat("castSpeed", "Cast Speed", "percent", "Active", "Offence")
stat("critChance", "Critical Strike Chance", "percent", "Active", "Offence", "critChance")
stat("critMultiplier", "Critical Strike Multiplier", "percent", "Active", "Offence")
stat("accuracy", "Accuracy Rating", "flat", "Reserved", "Offence")

-- Resources
stat("maxLife", "Maximum Life", "flat", "Active", "Resources")
stat("maxMana", "Maximum Mana", "flat", "Active", "Resources")
stat("lifeRegen", "Life Regeneration per second", "flat", "Active", "Resources")
stat("manaRegen", "Mana Regeneration Rate", "percent", "Active", "Resources")
stat("lifeLeech", "Physical Attack Damage Leeched as Life", "percent", "Reserved", "Resources")
stat("manaLeech", "Physical Attack Damage Leeched as Mana", "percent", "Reserved", "Resources")
stat("lifeOnHit", "Life gained for each Enemy hit", "flat", "Reserved", "Resources")

-- Defences
stat("armour", "Armour", "flat", "Reserved", "Defences", "armour")
stat("evasion", "Evasion Rating", "flat", "Reserved", "Defences", "evasion")
stat("blockChance", "Chance to Block", "points", "Reserved", "Defences", "blockChance")
stat("spellSuppression", "Chance to Suppress Spell Damage", "points", "Reserved", "Defences")
stat("fireResistance", "Fire Resistance", "points", "Display", "Resistances")
stat("coldResistance", "Cold Resistance", "points", "Display", "Resistances")
stat("lightningResistance", "Lightning Resistance", "points", "Display", "Resistances")
stat("holyResistance", "Holy Resistance", "points", "Display", "Resistances")
stat("chaosResistance", "Chaos Resistance", "points", "Display", "Resistances")
stat("allElementalResistance", "all Elemental Resistances", "points", "Display", "Resistances")
stat("maxFireResistance", "maximum Fire Resistance", "points", "Display", "Resistances")
stat("maxColdResistance", "maximum Cold Resistance", "points", "Display", "Resistances")
stat("maxLightningResistance", "maximum Lightning Resistance", "points", "Display", "Resistances")
stat("maxHolyResistance", "maximum Holy Resistance", "points", "Display", "Resistances")
stat("maxChaosResistance", "maximum Chaos Resistance", "points", "Display", "Resistances")

-- Attributes (existing Phase 1 attributes; item bonuses become extraAttributes in P2.9)
stat("strength", "Strength", "flat", "Active", "Attributes")
stat("dexterity", "Dexterity", "flat", "Active", "Attributes")
stat("intelligence", "Intelligence", "flat", "Active", "Attributes")
stat("allAttributes", "all Attributes", "flat", "Active", "Attributes")

-- Utility
stat("movementSpeed", "Movement Speed", "percent", "Active", "Utility")

return table.freeze({
	DamageTypes = DamageTypes,
	ElementalTypes = ElementalTypes,
	Ailments = Ailments,
	Operations = Operations,
	Defs = table.freeze(Defs),
	-- Resistances [Preliminary]: normal cap 75%; maximum-resistance modifiers raise the cap
	-- up to HardMaxResistance. allElementalResistance applies to Fire, Cold and Lightning only.
	ResistanceCap = 75,
	HardMaxResistance = 90,
	-- Modifier tags used by affixes for future filtering, crafting and ailments.
	ModifierTags = table.freeze({
		"Damage",
		"Physical",
		"Elemental",
		"Fire",
		"Cold",
		"Lightning",
		"Holy",
		"Chaos",
		"Attack",
		"Spell",
		"Speed",
		"Critical",
		"Life",
		"Mana",
		"Defences",
		"Resistance",
		"Attribute",
		"Movement",
		"Poison",
		"Bleed",
		"Ignite",
		"Chill",
		"Freeze",
		"Shock",
	}),
})
