--!strict
--[[
	Enemy definitions and enemy-simulation settings [Preliminary]. Documented in docs/BALANCE.md.
	Pure data (no Roblox types) so it is validated by unit tests.

	Enemies are simulated on the server as plain data (no Humanoids) and rendered by clients.
	Attack timeline (seconds from attack start):
	  0 ............ attackWindup ....... + attackImpactTime ... + attackRecovery
	  [Windup: telegraph shown]  [Attacking: damage at end]   [Recovery]
	The attack area is LOCKED when the windup starts, so stepping out of the telegraph
	before impact avoids the hit. attackInterval is the minimum time between attack starts.
]]

export type EnemyDefinition = {
	id: string,
	displayName: string,
	level: number,
	maxHealth: number,
	damage: { min: number, max: number, damageType: string },
	moveSpeed: number, -- studs per second
	attackInterval: number, -- seconds between attack starts
	attackWindup: number, -- telegraph time before the strike
	attackImpactTime: number, -- strike animation time; damage lands at its end
	attackRecovery: number, -- pause after the strike before chasing again
	attackRange: number, -- start an attack when the target is this close (edge to centre)
	attackOffset: number, -- attack area centre, studs in front of the enemy
	attackRadius: number, -- attack area radius
	radius: number, -- collision radius (projectile hits, separation)
	height: number,
	spawnTime: number, -- seconds rising from the ground; untargetable and harmless meanwhile
	separationRadius: number, -- enemies closer than this push apart
	separationStrength: number, -- push speed as a fraction of moveSpeed
}

local Definitions: { [string]: EnemyDefinition } = {
	LesserDemon = {
		id = "LesserDemon",
		displayName = "Lesser Demon",
		level = 1,
		maxHealth = 40,
		damage = { min = 5, max = 8, damageType = "Physical" },
		moveSpeed = 10,
		attackInterval = 1.5,
		attackWindup = 0.5,
		attackImpactTime = 0.15,
		attackRecovery = 0.45,
		attackRange = 4,
		attackOffset = 2,
		attackRadius = 2.5,
		radius = 1.4,
		height = 5,
		spawnTime = 0.8,
		separationRadius = 3.2,
		separationStrength = 1.2,
	},
}

local Simulation = table.freeze({
	TickRate = 20, -- server AI steps per second (fixed rate, one loop for all enemies)
	SnapshotRate = 15, -- position snapshots per second (unreliable)
	KeyframeInterval = 1, -- seconds; every enemy is resent at least this often (heals lost packets)
	MaxEntriesPerPacket = 80, -- 6 + 80 * 10 = 806 bytes < ~900 byte unreliable limit
	MaxEnemies = 400, -- hard cap on simultaneously alive enemies
	PlayerHitRadius = 1, -- player body radius used for enemy attack hits
	GridCellSize = 8, -- spatial grid cell size (studs)
	SyncRequestCooldown = 2, -- seconds between full-sync requests per player
	DeathRemoveDelay = 0, -- seconds; enemies leave the registry on the same tick they die
	TargetSearchRadius = 400, -- enemies chase players within this distance
})

-- Prototype monster-level scaling [Preliminary – testing formulas, NOT final Abyss scaling].
-- Health = base × HealthGrowth^(level − 1), damage = base × DamageGrowth^(level − 1),
-- each clamped to a technical maximum. Level and XP scaling are separate (Config/Experience).
local Scaling = table.freeze({
	HealthGrowth = 1.10,
	DamageGrowth = 1.06,
	MinLevel = 1,
	MaxLevel = 255,
	MaxHealth = 1e9,
	MaxDamage = 1e6,
})

-- Client rendering (cosmetic only).
local Rendering = table.freeze({
	InterpolationDelay = 0.11, -- seconds behind the newest snapshot (smooths 15 Hz updates)
	MaxPooledModels = 400,
	HitFlashTime = 0.12,
	DeathTime = 0.45, -- death animation length before the model returns to the pool
	HealthBarMaxDistance = 160,
	RecentlyRemovedMemory = 3, -- seconds stale snapshots of removed enemies are ignored
	SyncRequestCooldown = 2, -- client-side; the server also rate limits
})

return table.freeze({
	Definitions = Definitions,
	Simulation = Simulation,
	Scaling = Scaling,
	Rendering = Rendering,
})
