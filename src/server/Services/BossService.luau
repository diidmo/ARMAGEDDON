--!strict
--[[
	BossService – boss encounters on top of the enemy system (M8). [Preliminary values]

	- A boss is an EnemyService enemy (attackKind "Boss", tag "Boss"): it is in TargetRegistry,
	  so Holy Bolt, Flame of Judgment (uniform random targeting, no priority), splash, crits and
	  stat modifiers damage it with no combat special cases. Its behaviour is BossBrain, stepped
	  by EnemyService's fixed-rate loop through RegisterBrain("Boss", ...).
	- Attacks (Config/Bosses): committed at windup start, executed exactly once at windup end,
	  validated on the server with Util/BossMath (circle / cone geometry, radial directions).
	  Radial projectiles reuse ProjectileService through EnemyService.FireProjectile.
	- Phases: EnemyService calls onHealthChanged on every non-lethal health change (damage or the
	  dev SetHealth); BossBrain enters each phase once and queues its summon. M9: a summon
	  places its enemies in a ring around the boss (BossMath.formationPositions: inside the
	  arena, away from players, separated; invalid spots relocated, not clamped). Positions are
	  fixed when the sequence starts. Clients play a lava vortex per position; the enemy spawns
	  at the end of the buildup (the eruption) and finishes rising in `emergence` seconds.
	  Limited by the boss's summon cap and EnemyService.MaxEnemies; summons award no XP.
	- Death: EnemyService removes the boss once (XP once via ProgressionService, with the boss's
	  experience multiplier); here pending summons/vortices are cancelled, boss summons and enemy
	  projectiles are cleared and OnDefeated callbacks run (WaveService -> victory).
	- One active boss at a time (prototype); the data is per boss so multi-boss can follow.
	- Clients: EnemyEvents messages (via EnemyService.Broadcast)
	    { "B", id, attackId, x, z, dirX, dirZ, windup, recovery, novaAngle }  windup started
	    { "X", id, attackId, x, z, dirX, dirZ, novaAngle }                     executed
	    { "P", id, phase }                                                     phase entered
	    { "L", id, { x1, z1, ... }, buildup, eruption, emergence, fade }       summon vortices
	    { "C", id }                                                            vortices cancelled
	  and attributes on ReplicatedStorage.BossState (HUD): Active, BossId, Name, Title, Level,
	  Health, MaxHealth, Phase, PhaseCount, Thresholds ("0.7,0.3"), XpEligible.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.Arena)
local BossesConfig = require(ReplicatedStorage.Shared.Config.Bosses)
local EnemiesConfig = require(ReplicatedStorage.Shared.Config.Enemies)
local BossMath = require(ReplicatedStorage.Shared.Util.BossMath)
local DamageMath = require(ReplicatedStorage.Shared.Util.DamageMath)
local EnemyScaling = require(ReplicatedStorage.Shared.Util.EnemyScaling)
local WaveMath = require(ReplicatedStorage.Shared.Util.WaveMath)
local BossBrain = require(script.Parent.Parent.Combat.BossBrain)
local TargetRegistry = require(script.Parent.Parent.Combat.TargetRegistry)
local CharacterService = require(script.Parent.CharacterService)
local EnemyService = require(script.Parent.EnemyService)
local ProjectileService = require(script.Parent.ProjectileService)

local BOSS_TAG = "Boss"
local SUMMON_TAG = BossesConfig.SummonTag
local STATE_OBJECT_NAME = "BossState"
local PLAYER_RADIUS = EnemiesConfig.Simulation.PlayerHitRadius

export type SpawnOptions = { xpEligible: boolean, level: number? }
export type DefeatedCallback = (bossId: string, xpEligible: boolean) -> ()

type Active = {
	id: number,
	bossId: string,
	def: BossesConfig.BossDefinition,
	brain: BossBrain.Boss,
	level: number,
	xpEligible: boolean,
	damage: { [string]: { min: number, max: number } }, -- per attack, scaled to the level
	token: number,
}

type PendingSpawn = {
	typeId: string,
	x: number,
	z: number,
	level: number,
	xpEligible: boolean,
	emergeTime: number,
	faceX: number,
	faceZ: number,
}

local BossService = {}

local rng = Random.new()
local active: Active? = nil
local token = 0
local pendingSpawns: { { at: number, token: number, entry: PendingSpawn } } = {}
local defeatedCallbacks: { DefeatedCallback } = {}
local stateObject: Configuration

-- Set for the duration of each boss step (EnemyService passes its own helpers).
local currentFind: (number, number) -> (boolean, number, number) = function(_x: number, _z: number)
	return false, 0, 0
end
local currentClamp: (number, number) -> (number, number) = function(x, z)
	return x, z
end

local function publish()
	local boss = active
	stateObject:SetAttribute("Active", boss ~= nil)
	if not boss then
		stateObject:SetAttribute("Health", 0)
		return
	end
	local health, maxHealth = EnemyService.GetHealth(boss.id)
	local thresholds = {}
	for index, phase in boss.def.phases do
		if index > 1 then
			table.insert(thresholds, tostring(phase.threshold))
		end
	end
	stateObject:SetAttribute("BossId", boss.bossId)
	stateObject:SetAttribute("Name", boss.def.displayName)
	stateObject:SetAttribute("Title", boss.def.title)
	stateObject:SetAttribute("Level", boss.level)
	stateObject:SetAttribute("Health", health or 0)
	stateObject:SetAttribute("MaxHealth", maxHealth or 1)
	stateObject:SetAttribute("Phase", boss.brain.phase)
	stateObject:SetAttribute("PhaseCount", #boss.def.phases)
	stateObject:SetAttribute("Thresholds", table.concat(thresholds, ","))
	stateObject:SetAttribute("XpEligible", boss.xpEligible)
end

local function isCurrent(brain: BossBrain.Boss): Active?
	local boss = active
	if boss and boss.brain == brain and brain.state ~= BossBrain.States.Dead then
		return boss
	end
	return nil
end

local function rollDamage(boss: Active, attackId: string): number
	local range = boss.damage[attackId]
	if not range then
		return 0
	end
	return DamageMath.rollInteger(range.min, range.max, rng:NextNumber())
end

local function onAttackStarted(brain: BossBrain.Boss, attack: BossBrain.Attack)
	if not isCurrent(brain) then
		return
	end
	EnemyService.Broadcast({
		"B",
		brain.id,
		attack.id,
		brain.attackX,
		brain.attackZ,
		brain.dirX,
		brain.dirZ,
		brain.windup,
		brain.recovery,
		brain.novaAngle,
	})
end

local function onAttackExecuted(brain: BossBrain.Boss, attackRef: BossBrain.Attack)
	local boss = isCurrent(brain)
	if not boss then
		return -- never attack after death
	end
	local attack = boss.def.attacks[attackRef.id]
	if attack.kind == "Circle" then
		local radius = attack.radius or 0
		EnemyService.ForEachLivingPlayer(function(player, px, pz)
			if BossMath.insideCircle(brain.attackX, brain.attackZ, radius, px, pz, PLAYER_RADIUS) then
				CharacterService.ApplyDamage(player, rollDamage(boss, attack.id))
			end
		end)
	elseif attack.kind == "Cone" then
		local radius, angle = attack.radius or 0, attack.angle or 0
		EnemyService.ForEachLivingPlayer(function(player, px, pz)
			if
				BossMath.insideCone(
					brain.attackX,
					brain.attackZ,
					brain.dirX,
					brain.dirZ,
					radius,
					angle,
					px,
					pz,
					PLAYER_RADIUS
				)
			then
				CharacterService.ApplyDamage(player, rollDamage(boss, attack.id))
			end
		end)
	elseif attack.kind == "Radial" and attack.projectileId then
		local enemyDef = EnemiesConfig.Definitions[boss.bossId]
		local height = ArenaConfig.FloorY + (attack.projectileHeight or enemyDef.height * 0.3)
		local launch = enemyDef.radius + 0.5
		for _, direction in BossMath.radialDirections(attack.count or 0, brain.novaAngle, attack.spread or 360) do
			EnemyService.FireProjectile(
				brain.id,
				attack.projectileId,
				Vector3.new(brain.x + direction.x * launch, height, brain.z + direction.z * launch),
				Vector3.new(direction.x, 0, direction.z),
				rollDamage(boss, attack.id)
			)
		end
	end
	EnemyService.Broadcast({
		"X",
		brain.id,
		attack.id,
		brain.attackX,
		brain.attackZ,
		brain.dirX,
		brain.dirZ,
		brain.novaAngle,
	})
end

local function pendingSummonCount(): number
	return #pendingSpawns
end

local function onSummon(brain: BossBrain.Boss, summonId: string)
	local boss = isCurrent(brain)
	local group = boss and boss.def.summons[summonId]
	if not boss or not group then
		return
	end
	local order = WaveMath.spawnOrder(group.enemies)
	local allowance = BossMath.summonAllowance(
		#order,
		EnemyService.GetCount(SUMMON_TAG) + pendingSummonCount(),
		boss.def.maxActiveSummons,
		EnemyService.GetCapacity() - pendingSummonCount()
	)
	if allowance <= 0 then
		print(string.format("[BossService] %s: summon skipped (summon/enemy limit reached)", boss.def.displayName))
		return
	end
	local formation, vortex = group.formation, group.vortex
	local players = {}
	EnemyService.ForEachLivingPlayer(function(_player, px, pz)
		table.insert(players, { x = px, z = pz })
	end)
	local startAngle = if formation.randomOffset then rng:NextNumber() * math.pi * 2 else 0
	-- Centre fixed at the boss's position NOW; the markers never follow the boss afterwards.
	local cx, cz = brain.x, brain.z
	local positions = BossMath.formationPositions(cx, cz, allowance, formation.radius, startAngle, {
		half = ArenaConfig.Size / 2,
		edgeMargin = formation.edgeMargin,
		minSeparation = formation.minSeparation,
		minPlayerDistance = formation.minPlayerDistance,
		players = players,
	})
	if #positions == 0 then
		print(string.format("[BossService] %s: summon skipped (no valid positions)", boss.def.displayName))
		return
	end
	local timeline = BossMath.summonTimeline(vortex)
	local spawnAt = os.clock() + timeline.spawnAt
	local flat = {}
	for index, point in positions do
		table.insert(pendingSpawns, {
			at = spawnAt,
			token = boss.token,
			entry = {
				typeId = order[index],
				x = point.x,
				z = point.z,
				level = boss.level,
				xpEligible = group.experience,
				emergeTime = vortex.emergence,
				faceX = cx - point.x,
				faceZ = cz - point.z,
			},
		})
		table.insert(flat, point.x)
		table.insert(flat, point.z)
	end
	EnemyService.Broadcast({ "L", brain.id, flat, vortex.buildup, vortex.eruption, vortex.emergence, vortex.fade })
	print(
		string.format(
			"[BossService] %s summons %s: %d of %d (ring r=%d around %.0f, %.0f)",
			boss.def.displayName,
			summonId,
			#positions,
			#order,
			formation.radius,
			cx,
			cz
		)
	)
end

local context: BossBrain.Context = {
	findTarget = function(brain)
		return currentFind(brain.x, brain.z)
	end,
	clamp = function(x, z)
		return currentClamp(x, z)
	end,
	onAttackStarted = onAttackStarted,
	onAttackExecuted = onAttackExecuted,
	onSummon = onSummon,
	random = function()
		return rng:NextNumber()
	end,
}

local function stepBoss(brain: any, dt: number, findTargetAt, clamp)
	currentFind, currentClamp = findTargetAt, clamp
	BossBrain.step(brain :: BossBrain.Boss, dt, context)
end

local function onBossHealthChanged(id: number, health: number, maxHealth: number)
	local boss = active
	if not boss or boss.id ~= id then
		return
	end
	for _, phase in BossBrain.updatePhase(boss.brain, health / math.max(maxHealth, 1)) do
		EnemyService.Broadcast({ "P", id, phase })
		print(string.format("[BossService] %s entered phase %d", boss.def.displayName, phase))
	end
	stateObject:SetAttribute("Health", health)
	stateObject:SetAttribute("Phase", boss.brain.phase)
end

-- Clears everything owned by boss encounters (summons, pending vortices, enemy projectiles).
local function clearOwned()
	if #pendingSpawns > 0 then
		EnemyService.Broadcast({ "C", 0 }) -- clients drop vortices still building up
	end
	table.clear(pendingSpawns)
	EnemyService.Clear(SUMMON_TAG, "Cleared")
	ProjectileService.ClearFaction(TargetRegistry.Factions.Enemies, "Expired")
end

local function onEnemyRemoved(id: number, _tag: string, reason: string, _info: EnemyService.RemovedInfo)
	local boss = active
	if not boss or boss.id ~= id then
		return
	end
	BossBrain.kill(boss.brain) -- cancels pending phase effects and forced attacks
	active = nil
	clearOwned()
	publish()
	if reason == "Killed" then
		print(
			string.format(
				"[BossService] %s defeated (XP %s)",
				boss.def.displayName,
				if boss.xpEligible then "awarded to the killing blow" else "OFF – dev spawn"
			)
		)
		for _, callback in defeatedCallbacks do
			local ok, err = pcall(callback, boss.bossId, boss.xpEligible)
			if not ok then
				warn("[BossService] defeated callback error: " .. tostring(err))
			end
		end
	end
end

local function onHeartbeat()
	if #pendingSpawns == 0 then
		return
	end
	local boss = active
	-- Spawns exactly at the eruption; entries of a dead/reset boss (old token) are dropped.
	for _, entry in BossMath.takeDueSpawns(pendingSpawns, os.clock(), boss and boss.token) do
		EnemyService.Spawn(entry.typeId, entry.x, entry.z, SUMMON_TAG, {
			level = entry.level,
			xpEligible = entry.xpEligible,
			emergeTime = entry.emergeTime,
			faceX = entry.faceX,
			faceZ = entry.faceZ,
		})
	end
end

-- Boss spawn point: near the portal farthest from the living players.
local function spawnPosition(): (number, number)
	local best, bestScore = ArenaConfig.Portals[1], -math.huge
	for _, portal in ArenaConfig.Portals do
		local nearest = math.huge
		EnemyService.ForEachLivingPlayer(function(_player, px, pz)
			nearest = math.min(nearest, math.sqrt((portal.x - px) ^ 2 + (portal.z - pz) ^ 2))
		end)
		if nearest > bestScore then
			best, bestScore = portal, nearest
		end
	end
	local length = math.max(1e-3, math.sqrt(best.x * best.x + best.z * best.z))
	local distance = math.min(BossesConfig.SpawnDistanceFromCenter, length)
	return best.x / length * distance, best.z / length * distance
end

function BossService.Init()
	EnemyService.RegisterBrain("Boss", stepBoss)
	for id, def in BossesConfig.Definitions do
		local enemyDef = EnemiesConfig.Definitions[id]
		assert(enemyDef and enemyDef.attackKind == "Boss", "Boss " .. id .. " needs a Config/Enemies entry")
		assert(#def.phases >= 1 and def.phases[1].threshold == 1, "Boss " .. id .. ": phase 1 threshold must be 1")
		for _, phase in def.phases do
			for _, attackId in phase.attacks do
				assert(def.attacks[attackId], "Boss " .. id .. ": unknown attack " .. attackId)
			end
			assert(phase.summon == nil or def.summons[phase.summon], "Boss " .. id .. ": unknown summon")
		end
	end
	stateObject = Instance.new("Configuration")
	stateObject.Name = STATE_OBJECT_NAME
	stateObject:SetAttribute("Active", false)
	stateObject.Parent = ReplicatedStorage
end

function BossService.Start()
	EnemyService.OnRemoved(onEnemyRemoved)
	RunService.Heartbeat:Connect(onHeartbeat)
end

--[[
	Spawns boss `bossId` (Config/Bosses) at its authored level unless options.level is given.
	Returns the enemy id, or nil if a boss is already active (no duplicates) or the cap is hit.
]]
function BossService.Spawn(bossId: string, options: SpawnOptions): number?
	if active then
		return nil
	end
	local def = BossesConfig.Definitions[bossId]
	local enemyDef = EnemiesConfig.Definitions[bossId]
	assert(def and enemyDef, "Unknown boss: " .. bossId)
	local level = EnemyScaling.clampLevel(EnemiesConfig.Scaling, options.level or def.level)
	local scaleLevel = EnemyScaling.relativeLevel(EnemiesConfig.Scaling, level, enemyDef.level)
	local damage = {}
	for attackId, attack in def.attacks do
		local low, high = EnemyScaling.damage(EnemiesConfig.Scaling, attack.damage.min, attack.damage.max, scaleLevel)
		damage[attackId] = { min = low, max = high }
	end

	token += 1
	local brain: BossBrain.Boss? = nil
	local x, z = spawnPosition()
	local id = EnemyService.Spawn(bossId, x, z, BOSS_TAG, {
		level = level,
		xpEligible = options.xpEligible,
		experienceMultiplier = def.experienceMultiplier,
		onHealthChanged = onBossHealthChanged,
		createBrain = function(newId, sx, sz, yaw)
			local created = BossBrain.new(newId, def :: any, sx, sz, yaw, enemyDef.spawnTime)
			brain = created
			return created
		end,
	})
	if not id or not brain then
		return nil
	end
	active = {
		id = id,
		bossId = bossId,
		def = def,
		brain = brain,
		level = level,
		xpEligible = options.xpEligible,
		damage = damage,
		token = token,
	}
	publish()
	print(
		string.format(
			"[BossService] %s spawned (level %d, %d HP, XP %s)",
			def.displayName,
			level,
			select(2, EnemyService.GetHealth(id)) or 0,
			if options.xpEligible then "ON" else "OFF"
		)
	)
	return id
end

-- Removes the active boss (if any) and everything boss encounters own. reason goes to clients.
function BossService.Despawn(reason: string?)
	if active then
		EnemyService.Clear(BOSS_TAG, reason or "Reset") -- onEnemyRemoved cleans up
	end
	clearOwned()
	publish()
end

-- Studio profiler: summons waiting for their eruption.
function BossService.GetPendingSummonCount(): number
	return #pendingSpawns
end

function BossService.IsActive(): boolean
	return active ~= nil
end

function BossService.OnDefeated(callback: DefeatedCallback)
	table.insert(defeatedCallbacks, callback)
end

-- Studio: sets the boss's health to a fraction of its maximum (phases trigger normally; never
-- kills, so no XP). Returns false without an active boss.
function BossService.SetHealthFraction(fraction: number): boolean
	local boss = active
	if not boss then
		return false
	end
	local _, maxHealth = EnemyService.GetHealth(boss.id)
	return EnemyService.SetHealth(boss.id, (maxHealth or 1) * math.clamp(fraction, 0, 1))
end

-- Studio: the attack runs next, after the current one (never overlapping).
function BossService.ForceAttack(attackId: string): boolean
	local boss = active
	return boss ~= nil and BossBrain.force(boss.brain, attackId)
end

-- Studio: queues the boss's summon (the first phase summon in its definition).
function BossService.ForceSummon(): boolean
	local boss = active
	if not boss then
		return false
	end
	for _, phase in boss.def.phases do
		if phase.summon then
			return BossBrain.queueSummon(boss.brain, phase.summon)
		end
	end
	return false
end

--[[
	Studio: moves the boss next to a wall (DevWallOffset studs from the wall nearest to it, or
	`corner` = into the nearest corner) so the formation's wall handling can be checked.
]]
function BossService.DevMoveNearWall(corner: boolean): boolean
	local boss = active
	if not boss then
		return false
	end
	local limit = ArenaConfig.Size / 2 - BossesConfig.DevWallOffset
	local brain = boss.brain
	local sx = if brain.x >= 0 then 1 else -1
	local sz = if brain.z >= 0 then 1 else -1
	if corner then
		brain.x, brain.z = sx * limit, sz * limit
	elseif math.abs(brain.x) >= math.abs(brain.z) then
		brain.x = sx * limit
	else
		brain.z = sz * limit
	end
	return true
end

-- Studio: queues `count` summons back to back (limits still apply).
function BossService.ForceSummons(count: number): number
	local queued = 0
	for _ = 1, count do
		if BossService.ForceSummon() then
			queued += 1
		end
	end
	return queued
end

return BossService
