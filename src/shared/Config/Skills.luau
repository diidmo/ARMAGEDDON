--!strict
--[[
	Skill definitions [Preliminary, experimental values]. Documented in docs/BALANCE.md.
	Pure data (no Roblox types) so it is validated by unit tests.

	castTime is the time per cast at 100% cast speed: casts per second = 1 / castTime.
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

export type SkillDefinition = {
	id: string,
	displayName: string,
	classId: string,
	tags: { string },
	description: string,
	damage: { min: number, max: number, damageType: string },
	castTime: number,
	manaCost: number,
	critChance: number, -- 0..1
	critMultiplier: number,
	projectile: ProjectileSpec?,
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
}

return Skills
