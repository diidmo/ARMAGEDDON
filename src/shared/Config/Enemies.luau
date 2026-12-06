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

	M8: attackKind "Boss" (The Gatekeeper): behaviour in Config/Bosses, run by BossBrain.
	`level` is the authored level of the stats: an enemy spawned at monster level L is scaled by
	(L − level) levels, so bosses authored at their encounter level are never scaled twice.

	M7: attackKind "Ranged" (Infernal Imp): keeps its distance with hysteresis (approach beyond
	approachDistance until preferredDistance, retreat inside retreatDistance until
	retreatStopDistance), stands still during the windup while turning to its target, then
	fires projectile `projectileId` (Projectiles below) at the target's position at the END of
	the windup. No homing. If it dies during the windup, nothing is fired.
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
	attackKind: string, -- "Melee" | "Ranged"
	-- Ranged only:
	preferredDistance: number?,
	approachDistance: number?,
	retreatDistance: number?,
	retreatStopDistance: number?,
	projectileId: string?,
	projectileHeight: number?, -- launch height above the floor
	bossId: string?, -- attackKind "Boss": Config/Bosses entry (M8)
}

-- Enemy projectiles (server-simulated by ProjectileService, faction "Enemies"). [Preliminary]
export type EnemyProjectile = {
	speed: number,
	maxDistance: number,
	radius: number,
	damageType: string,
}

local Projectiles: { [string]: EnemyProjectile } = {
	ImpFireball = { speed = 35, maxDistance = 55, radius = 0.7, damageType = "Fire" },
	-- M8: The Gatekeeper's Infernal Nova (16 at once, see Config/Bosses).
	GatekeeperNova = { speed = 30, maxDistance = 80, radius = 0.8, damageType = "Fire" },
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
		attackKind = "Melee",
	},
	-- M7 ranged demon [Preliminary]. Damage roll uses the shared enemy level scaling.
	InfernalImp = {
		id = "InfernalImp",
		displayName = "Infernal Imp",
		level = 1,
		maxHealth = 25,
		damage = { min = 8, max = 12, damageType = "Fire" },
		moveSpeed = 8,
		attackInterval = 2.5,
		attackWindup = 0.6, -- gathering fire (telegraph)
		attackImpactTime = 0.2, -- release pose after the projectile leaves
		attackRecovery = 0.4,
		attackRange = 45, -- may start an attack when the target is this close
		attackOffset = 0,
		attackRadius = 0,
		radius = 1.1,
		height = 3.6,
		spawnTime = 0.8,
		separationRadius = 3,
		separationStrength = 1.2,
		attackKind = "Ranged",
		preferredDistance = 25,
		approachDistance = 30, -- start approaching when farther than this
		retreatDistance = 15, -- start backing away when closer than this
		retreatStopDistance = 21, -- stop backing away at this distance
		projectileId = "ImpFireball",
		projectileHeight = 2.4,
	},
	-- M8 boss. Only the body, health, speed and level are used here; attacks, phases and
	-- summons are in Config/Bosses (BossBrain). maxHealth is FINAL at `level` (not re-scaled).
	Gatekeeper = {
		id = "Gatekeeper",
		displayName = "The Gatekeeper",
		level = 10,
		maxHealth = 2000,
		damage = { min = 0, max = 0, damageType = "Physical" }, -- unused: per-attack damage
		moveSpeed = 7,
		attackInterval = 0,
		attackWindup = 0,
		attackImpactTime = 0,
		attackRecovery = 0,
		attackRange = 0,
		attackOffset = 0,
		attackRadius = 0,
		radius = 2.6,
		height = 10,
		spawnTime = 2.5,
		separationRadius = 0,
		separationStrength = 0,
		attackKind = "Boss",
		bossId = "Gatekeeper",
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
	Projectiles = Projectiles,
	Simulation = Simulation,
	Scaling = Scaling,
	Rendering = Rendering,
})
