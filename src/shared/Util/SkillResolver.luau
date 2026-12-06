--!strict
--[[
	SkillResolver – turns a BASE skill definition (Config/Skills) plus modifiers into the
	RESOLVED runtime parameters that gameplay code uses. Pure Luau, unit-tested with Lune,
	used by the server (authoritative) and by the client (tooltips, local gating only).

	This is the extension point for future skill levels, passive trees, equipment affixes,
	unique items and Divine Runes (support runes): they will all produce Modifiers, and
	skills never have to be rewritten. M5 implements only what Flame of Judgment needs
	[Preliminary – stacking rules not final]:

	  damage        = base roll × (1 + increasedDamage) × Π(1 + moreDamage)      (DamageMath)
	  reuse speed   = castTime / (1 + increasedSpeed)   (attack OR cast speed, decided by the
	                  modifier source from skill tags – see CharacterStats.skillModifiers)
	  target count  = baseTargets + baseAdditional + additionalTargets  (clamped to a technical cap)
	  splash radius = baseRadius × sqrt(1 + increasedAreaOfEffect)       (AoE scales AREA, not radius)
	  splash %      = (basePercent + splashDamagePoints) × (1 + increasedSplashDamage)
	  targeting range is NOT affected by area of effect.

	Sources are merged with combine() (increased values add, "more" lists concatenate), so
	each bonus is applied exactly once, inside DamageMath. Splash derives from the FINAL beam
	damage, so damage bonuses are never applied to splash a second time.

	  crit chance   = base × (1 + increasedCritChance), clamped 0..1      (P2.2 equipment)
	  crit multi    = base + addedCritMultiplier                         (P2.2 equipment)

	Not implemented yet (planned modifier kinds): cooldown recovery, mana cost, extra
	projectiles, pierce, chain, behaviour modifiers.
]]

local SkillResolver = {}

export type Modifiers = {
	increasedDamage: number?, -- 0.5 = 50% increased (additive with other increased)
	moreDamage: { number }?, -- each entry multiplies separately: 0.2 = 20% more
	additionalTargets: number?, -- whole number
	increasedAreaOfEffect: number?, -- 1 = 100% increased area
	splashDamagePoints: number?, -- percentage points added to the base splash %, e.g. 20
	increasedSplashDamage: number?, -- 0.5 = 50% increased splash %
	increasedSpeed: number?, -- 0.1 = 10% faster casts/attacks of THIS skill (shorter castTime)
	increasedCritChance: number?, -- P2.2: 0.2 = 20% increased critical strike chance (of the base)
	addedCritMultiplier: number?, -- P2.2: 0.1 = +10% critical strike multiplier (added to the base)
}

export type Resolved = {
	skillId: string,
	damageMin: number,
	damageMax: number,
	damageType: string,
	increasedDamage: number,
	moreDamage: { number },
	critChance: number,
	critMultiplier: number,
	manaCost: number,
	cooldown: number,
	castInterval: number,
	reuseInterval: number, -- max(castInterval, cooldown): time between casts
	-- Beam parameters (zero/false when the skill has no beam).
	targetCount: number,
	range: number,
	splashFraction: number, -- 0.3 = 30% of the beam's damage
	splashRadius: number,
	impactDelay: number,
	retargetOnDeath: boolean,
}

local EMPTY: Modifiers = {}

local ADDITIVE_KEYS = {
	"increasedDamage",
	"additionalTargets",
	"increasedAreaOfEffect",
	"splashDamagePoints",
	"increasedSplashDamage",
	"increasedSpeed",
	"increasedCritChance",
	"addedCritMultiplier",
}

-- Merges modifier sets (nil entries are skipped). Additive fields sum; moreDamage lists concatenate.
function SkillResolver.combine(...: Modifiers?): Modifiers
	local result: { [string]: any } = {}
	for index = 1, select("#", ...) do
		local mods = select(index, ...)
		if mods then
			for _, key in ADDITIVE_KEYS do
				local value = (mods :: any)[key]
				if type(value) == "number" then
					result[key] = (result[key] or 0) + value
				end
			end
			if mods.moreDamage then
				local more = result.moreDamage or {}
				for _, value in mods.moreDamage do
					table.insert(more, value)
				end
				result.moreDamage = more
			end
		end
	end
	return result :: Modifiers
end

-- Radius after increased area of effect: area scales linearly, radius by the square root.
function SkillResolver.areaRadius(baseRadius: number, increasedArea: number): number
	return baseRadius * math.sqrt(math.max(0, 1 + increasedArea))
end

-- Splash damage from one beam's final rolled damage (whole number, never negative).
function SkillResolver.splashDamage(beamDamage: number, splashFraction: number): number
	return math.max(0, math.floor(beamDamage * splashFraction + 0.5))
end

function SkillResolver.resolve(skill: any, modifiers: Modifiers?, maxTargets: number?): Resolved
	local mods = modifiers or EMPTY
	local castInterval = skill.castTime / math.max(0.01, 1 + (mods.increasedSpeed or 0))
	local cooldown = skill.cooldown or 0

	local more = {}
	for _, value in mods.moreDamage or {} do
		table.insert(more, value)
	end

	local resolved: Resolved = {
		skillId = skill.id,
		damageMin = skill.damage.min,
		damageMax = skill.damage.max,
		damageType = skill.damage.damageType,
		increasedDamage = mods.increasedDamage or 0,
		moreDamage = more,
		critChance = math.clamp(skill.critChance * math.max(0, 1 + (mods.increasedCritChance or 0)), 0, 1),
		critMultiplier = skill.critMultiplier + (mods.addedCritMultiplier or 0),
		manaCost = skill.manaCost,
		cooldown = cooldown,
		castInterval = castInterval,
		reuseInterval = math.max(castInterval, cooldown),
		targetCount = 0,
		range = 0,
		splashFraction = 0,
		splashRadius = 0,
		impactDelay = 0,
		retargetOnDeath = false,
	}

	local beam = skill.beam
	if beam then
		local count = beam.targetCount + beam.additionalTargets + math.floor(mods.additionalTargets or 0)
		resolved.targetCount = math.clamp(count, 1, maxTargets or math.huge)
		resolved.range = beam.range
		local percent = (beam.splashPercent + (mods.splashDamagePoints or 0)) * (1 + (mods.increasedSplashDamage or 0))
		resolved.splashFraction = math.max(0, percent / 100)
		resolved.splashRadius = SkillResolver.areaRadius(beam.splashRadius, mods.increasedAreaOfEffect or 0)
		resolved.impactDelay = beam.impactDelay
		resolved.retargetOnDeath = beam.retargetOnDeath
	end
	return resolved
end

return SkillResolver
