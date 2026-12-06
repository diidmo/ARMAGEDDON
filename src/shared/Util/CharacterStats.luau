--!strict
--[[
	CharacterStats – the ONE place derived character statistics are calculated
	[Preliminary formulas]. Pure Luau, unit-tested with Lune.

	compute(): server-authoritative derived stats from level + attributes. CharacterService
	uses them for resources/regeneration and publishes them as Player attributes; clients only
	DISPLAY the published values (they never recalculate them).

	skillModifiers(): converts derived stats into SkillResolver modifiers for one skill, using
	skill tags. CombatService (authoritative) and the client UI (display) both call it, so
	stat bonuses enter the damage pipeline exactly once – through SkillResolver.
	  - increased Spell Damage        -> skills tagged "Spell"
	  - increased Physical Attack Dmg -> skills tagged "Attack" that deal Physical damage
	  - increased Attack Speed        -> skills tagged "Attack" (never spells: no cast speed)

	attributes = allocated points; extraAttributes = equipment (P2.2) / future passive attribute
	bonuses (kept separate from allocated points).

	P2.2 equipment: compute() takes the global item totals from Inventory/EquipmentStats
	(stat -> { flat, increased, more }) and applies the FUNCTIONAL subset:
	  maxLife, maxMana       (base + level + attributes + Σflat) × (1 + Σincreased) × more
	  lifeRegen              + Σflat (per second)
	  manaRegen              base regeneration × (1 + Σincreased)  ("Mana Regeneration Rate")
	  spellDamage            + Σincreased → increasedSpellDamage (skills tagged "Spell")
	  holyDamage             + Σincreased → increasedHolyDamage (skills dealing Holy damage)
	  critChance (global)    + Σincreased → increasedCritChance (all skills: base crit × (1 + inc))
	  critMultiplier         + Σflat → addedCritMultiplier (all skills: base multiplier + flat)
	  castSpeed              + Σincreased → increasedCastSpeed (Spell skills: shorter cast time;
	                         NEVER cooldown recovery)
	  movementSpeed          1 + Σincreased, clamped → movementSpeedMultiplier
	  resistances            display only (no mitigation yet): Fire/Cold/Lightning (+ all
	                         elemental), Holy, Chaos; capped at 75% (+ max resistance, ≤ 90%)
	Everything else on items is RESERVED (no gameplay effect) – see docs/ITEMIZATION_DESIGN.md.
]]

local CharacterStats = {}

-- Config/Attributes and Config/Character, passed in (keeps this module requirable from Lune).
export type StatConfig = {
	Attributes: any,
	Character: any,
	ItemStats: any?, -- Config/Items/Stats (resistance caps); needed when item totals are passed
	Inventory: any?, -- Config/Inventory (movement speed clamp)
}

export type Stats = {
	maxLife: number,
	maxMana: number,
	lifeRegen: number,
	manaRegen: number,
	increasedPhysicalAttackDamage: number,
	increasedSpellDamage: number,
	increasedAttackSpeed: number,
	-- P2.2 equipment stats
	increasedHolyDamage: number,
	increasedCritChance: number,
	addedCritMultiplier: number,
	increasedCastSpeed: number,
	movementSpeedMultiplier: number,
	fireResistance: number,
	coldResistance: number,
	lightningResistance: number,
	holyResistance: number,
	chaosResistance: number,
}

export type CharacterInput = {
	level: number,
	attributes: { [string]: number },
}

-- Stat keys that are replicated to clients (see PlayerAttributes.Stats).
CharacterStats.Keys = table.freeze({
	"maxLife",
	"maxMana",
	"lifeRegen",
	"manaRegen",
	"increasedPhysicalAttackDamage",
	"increasedSpellDamage",
	"increasedAttackSpeed",
	"increasedHolyDamage",
	"increasedCritChance",
	"addedCritMultiplier",
	"increasedCastSpeed",
	"movementSpeedMultiplier",
	"fireResistance",
	"coldResistance",
	"lightningResistance",
	"holyResistance",
	"chaosResistance",
})

CharacterStats.ResistanceTypes = table.freeze({ "Fire", "Cold", "Lightning", "Holy", "Chaos" })

type Accumulator = { flat: number, increased: number, more: number }

local function accOf(totals: { [string]: Accumulator }?, stat: string): Accumulator
	local acc = totals and totals[stat]
	return acc or { flat = 0, increased = 0, more = 1 }
end

function CharacterStats.compute(
	config: StatConfig,
	character: CharacterInput,
	extraAttributes: { [string]: number }?,
	itemTotals: { [string]: Accumulator }?
): Stats
	local AttributesConfig = config.Attributes
	local CharacterConfig = config.Character
	local stats: Stats = {
		maxLife = CharacterConfig.BaseMaxHealth,
		maxMana = CharacterConfig.BaseMaxMana,
		lifeRegen = CharacterConfig.HealthRegenPerSecond,
		manaRegen = CharacterConfig.ManaRegenPerSecond,
		increasedPhysicalAttackDamage = 0,
		increasedSpellDamage = 0,
		increasedAttackSpeed = 0,
		increasedHolyDamage = 0,
		increasedCritChance = 0,
		addedCritMultiplier = 0,
		increasedCastSpeed = 0,
		movementSpeedMultiplier = 1,
		fireResistance = 0,
		coldResistance = 0,
		lightningResistance = 0,
		holyResistance = 0,
		chaosResistance = 0,
	}
	local levelsGained = math.max(0, character.level - 1)
	stats.maxLife += AttributesConfig.PerLevel.maxLife * levelsGained
	stats.maxMana += AttributesConfig.PerLevel.maxMana * levelsGained

	for _, attributeId in AttributesConfig.Order do
		local points = (character.attributes[attributeId] or 0)
			+ (if extraAttributes then extraAttributes[attributeId] or 0 else 0)
		local bonuses = AttributesConfig.PerPoint[attributeId]
		for statKey, perPoint in bonuses do
			(stats :: any)[statKey] += perPoint * points
		end
	end

	if itemTotals then
		local function scaled(value: number, stat: string): number
			local acc = accOf(itemTotals, stat)
			return math.floor((value + acc.flat) * math.max(0, 1 + acc.increased) * acc.more + 0.5)
		end
		stats.maxLife = math.max(1, scaled(stats.maxLife, "maxLife"))
		stats.maxMana = math.max(0, scaled(stats.maxMana, "maxMana"))
		stats.lifeRegen += accOf(itemTotals, "lifeRegen").flat
		stats.manaRegen *= math.max(0, 1 + accOf(itemTotals, "manaRegen").increased)
		stats.increasedSpellDamage += accOf(itemTotals, "spellDamage").increased
		stats.increasedHolyDamage += accOf(itemTotals, "holyDamage").increased
		stats.increasedCritChance += accOf(itemTotals, "critChance").increased
		stats.addedCritMultiplier += accOf(itemTotals, "critMultiplier").flat
		stats.increasedCastSpeed += accOf(itemTotals, "castSpeed").increased
		local limits = config.Inventory and config.Inventory.MovementSpeedMultiplier
		local speed = 1 + accOf(itemTotals, "movementSpeed").increased
		stats.movementSpeedMultiplier = if limits then math.clamp(speed, limits.Min, limits.Max) else speed

		local itemStats = config.ItemStats
		local cap, hardMax = 75, 90
		local elemental = { Fire = true, Cold = true, Lightning = true }
		if itemStats then
			cap, hardMax = itemStats.ResistanceCap, itemStats.HardMaxResistance
			elemental = {}
			for _, damageType in itemStats.ElementalTypes do
				elemental[damageType] = true
			end
		end
		for _, damageType in CharacterStats.ResistanceTypes do
			local key = string.lower(damageType)
			local total = accOf(itemTotals, key .. "Resistance").flat
			if elemental[damageType] then
				total += accOf(itemTotals, "allElementalResistance").flat
			end
			local limit = math.min(hardMax, cap + accOf(itemTotals, "max" .. damageType .. "Resistance").flat);
			(stats :: any)[key .. "Resistance"] = math.min(total, limit)
		end
	end
	return stats
end

local function hasTag(skill: any, tag: string): boolean
	return table.find(skill.tags, tag) ~= nil
end

-- SkillResolver modifiers granted by character stats for one skill (see header).
function CharacterStats.skillModifiers(stats: { [string]: number }, skill: any): { [string]: any }
	local increasedDamage = 0
	local increasedSpeed = 0
	if hasTag(skill, "Spell") then
		increasedDamage += stats.increasedSpellDamage or 0
		increasedSpeed += stats.increasedCastSpeed or 0 -- P2.2: cast time only, never cooldown
	end
	if skill.damage.damageType == "Holy" then
		increasedDamage += stats.increasedHolyDamage or 0
	end
	if hasTag(skill, "Attack") then
		increasedSpeed += stats.increasedAttackSpeed or 0
		if skill.damage.damageType == "Physical" then
			increasedDamage += stats.increasedPhysicalAttackDamage or 0
		end
	end
	local modifiers: { [string]: any } = {}
	if increasedDamage ~= 0 then
		modifiers.increasedDamage = increasedDamage
	end
	if increasedSpeed ~= 0 then
		modifiers.increasedSpeed = increasedSpeed
	end
	local critChance = stats.increasedCritChance or 0
	if critChance ~= 0 then
		modifiers.increasedCritChance = critChance
	end
	local critMultiplier = stats.addedCritMultiplier or 0
	if critMultiplier ~= 0 then
		modifiers.addedCritMultiplier = critMultiplier
	end
	return modifiers
end

return CharacterStats
