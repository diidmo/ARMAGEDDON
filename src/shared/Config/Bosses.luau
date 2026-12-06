--!strict
--[[
	Boss definitions (M8) [Preliminary prototype values]. Documented in docs/BALANCE.md.
	Pure data (no Roblox types) so it is validated by unit tests.

	A boss is ALSO listed in Config/Enemies.Definitions (attackKind "Boss") so EnemyService can
	simulate, replicate and render it like any enemy (TargetRegistry, snapshots, health). Its
	behaviour – attacks, phases, summons, scheduling – lives here and runs in BossBrain.

	Stats are authored as FINAL values at `level`: a boss spawned at its own level gets exactly
	maxHealth and the listed attack damage. EnemyService scales relative to the authored level
	(level − def.level), so the normal wave scaling is never applied twice; a future campaign or
	endgame encounter can spawn the same boss at another level.

	Attack timeline: [Windup: telegraph, location/direction committed] -> execute (damage or
	projectiles, once) -> [Recovery] -> at least AttackGap before the next attack.
	Attack kinds:
	  Circle  ground circle of `radius`, centred `offset` studs towards the target (at most the
	          target's distance) – committed at the start of the windup.
	  Cone    frontal sector of `radius` and `angle` degrees, direction locked at windup start.
	  Radial  `count` projectiles spread evenly over `spread` degrees around the boss.
]]

export type BossAttack = {
	id: string,
	displayName: string,
	kind: string, -- "Circle" | "Cone" | "Radial"
	damage: { min: number, max: number, damageType: string },
	windup: number,
	recovery: number,
	cooldown: number, -- seconds from attack start until it may be chosen again
	weight: number, -- relative selection weight among valid attacks
	minRange: number, -- valid when the target's distance is within [minRange, maxRange]
	maxRange: number,
	radius: number?,
	offset: number?, -- Circle: max distance of the centre from the boss
	angle: number?, -- Cone: full angle in degrees
	projectileId: string?, -- Radial: Config/Enemies.Projectiles entry
	count: number?,
	spread: number?, -- Radial: degrees (360 = full ring)
	projectileHeight: number?,
}

export type BossPhase = {
	threshold: number, -- active when health fraction <= threshold (phase 1 = 1)
	attacks: { string },
	summon: string?, -- summon group triggered ONCE when the phase is entered
	increasedAttackSpeed: number, -- 0.25 = windups, recoveries, cooldowns and gaps ÷ 1.25
	increasedMoveSpeed: number,
}

-- M9: summons appear in a ring around the boss (positions fixed when the sequence starts).
export type SummonFormation = {
	radius: number, -- base ring radius around the boss (studs)
	randomOffset: boolean, -- random rotation of the ring per summon
	minSeparation: number, -- studs between summoned enemies
	minPlayerDistance: number, -- never closer than this to a living player
	edgeMargin: number, -- studs inside the arena walls
}

-- M9: lava vortex timeline per position. The enemy spawns at the END of buildup (the
-- eruption), already part-risen so it finishes emerging in `emergence` seconds.
export type SummonVortex = {
	buildup: number,
	eruption: number,
	emergence: number,
	fade: number,
}

export type SummonGroup = {
	enemies: { { id: string, count: number } },
	delay: number, -- seconds after the phase change before the vortices appear
	stagger: number, -- extra delay for each further summon queued at the same time
	experience: boolean, -- summons award XP (false in the prototype: no farming)
	formation: SummonFormation,
	vortex: SummonVortex,
}

export type BossDefinition = {
	id: string,
	displayName: string,
	title: string,
	classification: string,
	level: number,
	experienceMultiplier: number,
	moveSpeed: number,
	stopDistance: number, -- stops approaching at this centre distance
	attackGap: number, -- minimum seconds between the end of a recovery and the next attack
	maxRepeats: number, -- the same attack at most this many times in a row (if others are valid)
	maxActiveSummons: number,
	enrageTime: number?, -- nil = no enrage timer
	phases: { BossPhase },
	attacks: { [string]: BossAttack },
	summons: { [string]: SummonGroup },
}

local Gatekeeper: BossDefinition = {
	id = "Gatekeeper",
	displayName = "The Gatekeeper",
	title = "Guardian of the Infernal Gate",
	classification = "Boss, Demon",
	level = 10,
	experienceMultiplier = 10,
	moveSpeed = 7,
	stopDistance = 5,
	attackGap = 0.8,
	maxRepeats = 1,
	maxActiveSummons = 24,
	enrageTime = nil,

	phases = {
		{
			threshold = 1,
			attacks = { "InfernalSlam", "CrescentCleave" },
			summon = nil,
			increasedAttackSpeed = 0,
			increasedMoveSpeed = 0,
		},
		{
			threshold = 0.7,
			attacks = { "InfernalSlam", "CrescentCleave", "InfernalNova" },
			summon = "Legion",
			increasedAttackSpeed = 0,
			increasedMoveSpeed = 0,
		},
		{
			threshold = 0.3,
			attacks = { "InfernalSlam", "CrescentCleave", "InfernalNova" },
			summon = "Legion",
			increasedAttackSpeed = 0.25,
			increasedMoveSpeed = 0.2,
		},
	},

	attacks = {
		InfernalSlam = {
			id = "InfernalSlam",
			displayName = "Infernal Slam",
			kind = "Circle",
			damage = { min = 25, max = 35, damageType = "Physical" },
			windup = 1.2,
			recovery = 0.8,
			cooldown = 4,
			weight = 1,
			minRange = 0,
			maxRange = 16,
			radius = 12,
			offset = 6,
		},
		CrescentCleave = {
			id = "CrescentCleave",
			displayName = "Crescent Cleave",
			kind = "Cone",
			damage = { min = 15, max = 25, damageType = "Physical" },
			windup = 0.7,
			recovery = 0.6,
			cooldown = 2.5,
			weight = 1.2,
			minRange = 0,
			maxRange = 9,
			radius = 10,
			angle = 120,
		},
		InfernalNova = {
			id = "InfernalNova",
			displayName = "Infernal Nova",
			kind = "Radial",
			damage = { min = 12, max = 18, damageType = "Fire" },
			windup = 1,
			recovery = 1,
			cooldown = 7,
			weight = 1,
			minRange = 0,
			maxRange = 80,
			projectileId = "GatekeeperNova",
			count = 16,
			spread = 360,
			projectileHeight = 3,
		},
	},

	summons = {
		Legion = {
			enemies = { { id = "LesserDemon", count = 6 }, { id = "InfernalImp", count = 2 } },
			delay = 0.4,
			stagger = 1.5,
			experience = false,
			formation = {
				radius = 18,
				randomOffset = true,
				minSeparation = 4,
				minPlayerDistance = 6,
				edgeMargin = 6,
			},
			vortex = { buildup = 0.8, eruption = 0.2, emergence = 0.4, fade = 0.6 },
		},
	},
}

return table.freeze({
	Definitions = table.freeze({ Gatekeeper = Gatekeeper }),
	-- Studio dev and encounter settings.
	SummonTag = "BossSummon",
	SpawnDistanceFromCenter = 55, -- boss spawns near the portal farthest from the players
	DevWallOffset = 8, -- Studio "Summon Legion Near Wall": boss moved this far from a wall
})
