--!strict
--[[
	Skill definitions [Preliminary, experimental values]. Documented in docs/BALANCE.md.
	Pure data (no Roblox types) so it is validated by unit tests.

	These are BASE definitions. Runtime values (after skill levels, passives, equipment,
	Divine Runes ...) are produced by Util/SkillResolver; gameplay code uses resolved values.

	castTime is the time per cast at 100% cast speed: casts per second = 1 / castTime.
	cooldown (seconds, 0 = none) is separate from castTime; the longer of the two gates reuse.
	Rule [Approved, M3 review]: LMB basic attacks never cost mana (manaCost = 0). Secondary and
	active skills may cost mana and have cooldowns. Enforced by a unit test.
	Projectiles are released at the start of the cast for responsiveness; castTime gates
	how often the skill can be used.
]]

export type ProjectileSpec = {
	speed: number, -- studs per second
	maxDistance: number, -- studs
	radius: number, -- collision radius in studs
	count: number, -- projectiles per cast (only 1 supported in M3)
	pierce: number, -- extra targets passed through
	chain: number, -- extra chain bounces (not used yet)
}

-- Auto-targeted beam strikes from the sky (Flame of Judgment, M5).
export type BeamSpec = {
	targetCount: number, -- base primary targets (beams) per cast
	additionalTargets: number, -- base extra targets (modifiers add to this)
	range: number, -- studs around the caster in which targets are chosen (NOT changed by AoE)
	splashPercent: number, -- splash damage as % of the beam's rolled damage
	splashRadius: number, -- studs (scaled by increased area of effect)
	impactDelay: number, -- seconds between cast and impact
	retargetOnDeath: boolean, -- false: if the target dies first, strike its last position
}

export type SkillDefinition = {
	id: string,
	displayName: string,
	classId: string,
	tags: { string },
	description: string,
	damage: { min: number, max: number, damageType: string },
	castTime: number,
	cooldown: number, -- seconds; 0 = only castTime limits reuse
	manaCost: number,
	critChance: number, -- 0..1
	critMultiplier: number,
	projectile: ProjectileSpec?,
	beam: BeamSpec?,
}

local Skills: { [string]: SkillDefinition } = {
	HolyBolt = {
		id = "HolyBolt",
		displayName = "Holy Bolt",
		classId = "Archangel",
		tags = { "Spell", "Holy", "Projectile" },
		description = "Fires a projectile of divine energy towards the mouse cursor, damaging the first enemy it hits.",
		damage = { min = 15, max = 25, damageType = "Holy" },
		castTime = 0.5, -- 2 casts per second
		cooldown = 0,
		manaCost = 0, -- basic attack (LMB): never costs mana
		critChance = 0.05,
		critMultiplier = 1.5,
		projectile = {
			speed = 100,
			maxDistance = 90,
			radius = 0.6,
			count = 1,
			pierce = 0,
			chain = 0,
		},
	},

	FlameOfJudgment = {
		id = "FlameOfJudgment",
		displayName = "Flame of Judgment",
		classId = "Archangel",
		tags = { "Spell", "Holy", "AoE", "Beam" },
		description = "Calls down a beam of divine light from Heaven, striking a randomly selected nearby enemy. "
			.. "The primary target receives full damage; surrounding enemies receive a percentage as splash damage.",
		damage = { min = 45, max = 65, damageType = "Holy" },
		castTime = 0.25,
		cooldown = 2,
		manaCost = 20,
		critChance = 0.05,
		critMultiplier = 1.5,
		beam = {
			targetCount = 1,
			additionalTargets = 0,
			range = 60,
			splashPercent = 30,
			splashRadius = 8,
			impactDelay = 0.25,
			retargetOnDeath = false,
		},
	},
}

return Skills
