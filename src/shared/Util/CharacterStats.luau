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

	attributes = allocated points; extraAttributes = future equipment/passive attribute bonuses
	(kept separate from allocated points).
]]

local CharacterStats = {}

-- Config/Attributes and Config/Character, passed in (keeps this module requirable from Lune).
export type StatConfig = {
	Attributes: any,
	Character: any,
}

export type Stats = {
	maxLife: number,
	maxMana: number,
	lifeRegen: number,
	manaRegen: number,
	increasedPhysicalAttackDamage: number,
	increasedSpellDamage: number,
	increasedAttackSpeed: number,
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
})

function CharacterStats.compute(
	config: StatConfig,
	character: CharacterInput,
	extraAttributes: { [string]: number }?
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
	return modifiers
end

return CharacterStats
