--!strict
--[[
	EnemyService – centralized server-side enemy simulation (no Humanoids, no server models).

	- Enemies are plain data records. ONE fixed-rate loop (Config Enemies.Simulation.TickRate)
	  steps every enemy through EnemyBrain; no per-enemy loops, threads or remotes.
	- Each enemy is registered in TargetRegistry (id = enemy id, never reused), so projectiles
	  hit enemies exactly like training dummies. Dead enemies leave the registry immediately.
	- A spatial grid of living enemies serves separation queries.
	- Networking (see Shared/Net):
	    EnemyEvents (reliable, one batched FireAllClients per frame at most):
	      { "S", id, typeId, x, z, yaw, health, maxHealth, state, stateElapsed, level } spawn / upsert
	      { "D", id, reason }                                                     despawn
	      { "H", id, health }                                                     health changed
	      { "A", id, attackX, attackZ, attackRadius, windup }                     melee telegraph
	      { "R", id, windup }                                                     ranged windup (M7)
	      { "Y", { spawn records } }   full sync (sent only to the requesting player)
	    EnemySnapshot (unreliable, buffer, chunked): positions/yaw/state of enemies that changed,
	      plus every enemy at least once per KeyframeInterval so lost packets heal.
	    EnemySyncRequest (client -> server, rate limited): late join / unknown enemy id.
	- Enemy attacks damage players only through CharacterService.ApplyDamage.
	- M7 ranged enemies fire through ProjectileService (faction "Enemies", sourceId = enemy id);
	  the projectile hits players via their TargetRegistry targets and rolls this enemy's
	  (level-scaled) damage at launch. Fired only while the enemy is alive.
	- M8 bosses: an enemy whose attackKind has a registered custom brain (RegisterBrain, e.g.
	  "Boss" -> BossService/BossBrain) is stepped by that brain in this same loop; everything
	  else (TargetRegistry, snapshots, health, removal, XP callbacks) is shared. Health and
	  damage scale relative to the definition's authored level (level − def.level), so a boss
	  authored at its encounter level is never scaled twice. Spawn options can add an
	  experience multiplier and a health-changed callback (boss phases).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.Arena)
local EnemiesConfig = require(ReplicatedStorage.Shared.Config.Enemies)
local Net = require(ReplicatedStorage.Shared.Net)
local DamageMath = require(ReplicatedStorage.Shared.Util.DamageMath)
local EnemyScaling = require(ReplicatedStorage.Shared.Util.EnemyScaling)
local EnemySnapshot = require(ReplicatedStorage.Shared.Util.EnemySnapshot)
local RateLimiter = require(ReplicatedStorage.Shared.Util.RateLimiter)
local SpatialGrid = require(ReplicatedStorage.Shared.Util.SpatialGrid)
local EnemyBrain = require(script.Parent.Parent.Combat.EnemyBrain)
local TargetRegistry = require(script.Parent.Parent.Combat.TargetRegistry)
local CharacterService = require(script.Parent.CharacterService)
local ProjectileService = require(script.Parent.ProjectileService)

local SIM = EnemiesConfig.Simulation
local TICK = 1 / SIM.TickRate
local SNAPSHOT_INTERVAL = 1 / SIM.SnapshotRate
local MAX_TICKS_PER_FRAME = 3
local MOVE_EPSILON = 0.03 -- studs; smaller moves are not resent until the next keyframe

type Record = {
	id: number,
	typeId: string,
	def: EnemiesConfig.EnemyDefinition,
	brain: EnemyBrain.Enemy,
	target: TargetRegistry.Target,
	health: number,
	maxHealth: number,
	damageMin: number,
	damageMax: number,
	level: number,
	xpEligible: boolean,
	experienceMultiplier: number,
	onHealthChanged: ((number, number, number) -> ())?, -- (id, health, maxHealth); not on death
	custom: CustomStep?,
	killer: Player?, -- player who landed the killing blow
	alive: boolean,
	tag: string,
	centerY: number,
	sentX: number,
	sentZ: number,
	sentYaw: number,
	sentState: number,
	sentAt: number,
}

type PlayerSample = { player: Player, x: number, z: number }

-- Passed to OnRemoved callbacks. killer is set only for reason "Killed" by a player.
export type RemovedInfo = {
	level: number,
	xpEligible: boolean,
	killer: Player?,
	typeId: string,
	experienceMultiplier: number,
}
export type RemovedCallback = (id: number, tag: string, reason: string, info: RemovedInfo) -> ()

-- Options for Spawn(): monster level (scales health/damage) and XP eligibility.
-- M8: experienceMultiplier (bosses), onHealthChanged (boss phases), createBrain (custom brain
-- state for attackKinds registered with RegisterBrain; must expose x, z, yaw, state, stateElapsed).
export type SpawnOptions = {
	level: number?,
	xpEligible: boolean?,
	experienceMultiplier: number?,
	onHealthChanged: ((number, number, number) -> ())?,
	createBrain: ((id: number, x: number, z: number, yaw: number) -> any)?,
	-- M9: rise from the ground in this many seconds instead of def.spawnTime (boss summons
	-- emerging from a lava vortex). Normal brains only; the spawning state is otherwise unchanged.
	emergeTime: number?,
	-- M9: initial facing as a direction (default: towards the arena centre).
	faceX: number?,
	faceZ: number?,
}

-- Custom brain step: (brain, dt, findTarget(x, z) -> (found, x, z), clamp(x, z) -> (x, z)).
export type CustomStep = (
	any,
	number,
	(number, number) -> (boolean, number, number),
	(number, number) -> (number, number)
) -> ()

local EnemyService = {}

local rng = Random.new()
local list: { Record } = {}
local indexOf: { [number]: number } = {}
local countByTag: { [string]: number } = {}
local enemyGrid = SpatialGrid.new(SIM.GridCellSize)
local outbox: { any } = {}
local removedCallbacks: { RemovedCallback } = {}
local customBrains: { [string]: CustomStep } = {}
local playerSamples: { PlayerSample } = {}
local snapshotEntries: { EnemySnapshot.Entry } = {}
local snapshotSeq = 0
local tickAccumulator = 0
local snapshotAccumulator = 0
local syncLimiter = RateLimiter.new(1, 1 / SIM.SyncRequestCooldown)

local eventsRemote: RemoteEvent
local snapshotRemote: UnreliableRemoteEvent

-- Performance numbers for the Studio dev overlay (averaged over ~1 second).
-- M10: max tick time, measured tick rate, neighbour-query time (Studio only) and reliable
-- EnemyEvents traffic (batches and messages per second; byte sizes are not measurable).
local stats = {
	simMs = 0,
	simMsMax = 0,
	ticksPerSecond = 0,
	queryMs = 0,
	snapshotBytesPerSecond = 0,
	packetsPerSecond = 0,
	eventBatchesPerSecond = 0,
	eventMessagesPerSecond = 0,
}
local statWindow = {
	simTime = 0,
	simMax = 0,
	ticks = 0,
	queryTime = 0,
	bytes = 0,
	packets = 0,
	batches = 0,
	messages = 0,
	startedAt = os.clock(),
}
local profiling = false -- Studio: time neighbour queries (two os.clock calls per query)
local tickObserver: ((number) -> ())? = nil -- Studio profiler: receives each tick's duration (s)

local function queue(message: { any })
	table.insert(outbox, message)
end

local function spawnMessage(record: Record): { any }
	local brain = record.brain
	return {
		"S",
		record.id,
		record.typeId,
		brain.x,
		brain.z,
		brain.yaw,
		record.health,
		record.maxHealth,
		brain.state,
		brain.stateElapsed,
		record.level,
	}
end

local function walkableHalf(): number
	return ArenaConfig.Size / 2 - ArenaConfig.WalkableInset
end

local function clamp(x: number, z: number): (number, number)
	local half = walkableHalf()
	return math.clamp(x, -half, half), math.clamp(z, -half, half)
end

local function samplePlayers()
	table.clear(playerSamples)
	for _, player in Players:GetPlayers() do
		if CharacterService.IsAlive(player) then
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if root and root:IsA("BasePart") then
				local position = root.Position
				table.insert(playerSamples, { player = player, x = position.X, z = position.Z })
			end
		end
	end
end

local function findTarget(enemy: EnemyBrain.Enemy): (boolean, number, number)
	local bestDistanceSq = SIM.TargetSearchRadius * SIM.TargetSearchRadius
	local found, bestX, bestZ = false, 0, 0
	for _, sample in playerSamples do
		local dx, dz = sample.x - enemy.x, sample.z - enemy.z
		local distanceSq = dx * dx + dz * dz
		if distanceSq <= bestDistanceSq then
			bestDistanceSq = distanceSq
			found, bestX, bestZ = true, sample.x, sample.z
		end
	end
	return found, bestX, bestZ
end

local function findTargetAt(x: number, z: number): (boolean, number, number)
	return findTarget({ x = x, z = z } :: any)
end

local function forEachNeighbor(enemy: EnemyBrain.Enemy, radius: number, callback: (number, number) -> ())
	local started = if profiling then os.clock() else 0
	enemyGrid:query(enemy.x, enemy.z, radius, function(id, ox, oz)
		if id ~= enemy.id then
			callback(ox, oz)
		end
	end)
	if profiling then
		-- includes the separation callback work done per neighbour
		statWindow.queryTime += os.clock() - started
	end
end

local function onAttackStarted(enemy: EnemyBrain.Enemy)
	local def = enemy.def
	if EnemyBrain.isRanged(def) then
		queue({ "R", enemy.id, def.attackWindup })
		return
	end
	queue({ "A", enemy.id, enemy.attackX, enemy.attackZ, def.attackRadius, def.attackWindup })
end

local function onProjectileHit(projectile: ProjectileService.Projectile, target: TargetRegistry.Target, _hit: Vector3)
	local spec = EnemiesConfig.Projectiles[projectile.skillId]
	local amount = projectile.damage
	if type(amount) ~= "number" or amount <= 0 then
		return
	end
	target.applyDamage({
		amount = amount,
		isCrit = false,
		damageType = if spec then spec.damageType else "Fire",
		sourcePlayer = nil,
		skillId = projectile.skillId,
	})
end

local function onRangedAttack(enemy: EnemyBrain.Enemy, dirX: number, dirZ: number)
	local index = indexOf[enemy.id]
	local record = index and list[index]
	if not record or not record.alive then
		return -- a dead enemy never fires
	end
	local def = record.def
	local projectileId = def.projectileId
	local spec = projectileId and EnemiesConfig.Projectiles[projectileId]
	if not projectileId or not spec then
		return
	end
	local origin = Vector3.new(
		enemy.x + dirX * (def.radius + 0.3),
		ArenaConfig.FloorY + (def.projectileHeight or def.height * 0.6),
		enemy.z + dirZ * (def.radius + 0.3)
	)
	-- Damage is rolled at launch from this enemy's scaled range and applied once on hit.
	local damage = DamageMath.rollInteger(record.damageMin, record.damageMax, rng:NextNumber())
	ProjectileService.Spawn({
		owner = nil,
		ownerFaction = TargetRegistry.Factions.Enemies,
		skillId = projectileId,
		sourceId = enemy.id,
		damage = damage,
		castSeq = 0,
		origin = origin,
		direction = Vector3.new(dirX, 0, dirZ),
		speed = spec.speed,
		maxDistance = spec.maxDistance,
		radius = spec.radius,
		pierce = 0,
		onHit = onProjectileHit,
	})
end

local function onAttackImpact(enemy: EnemyBrain.Enemy, attackX: number, attackZ: number, radius: number)
	local index = indexOf[enemy.id]
	local record = index and list[index]
	if not record or not record.alive then
		return
	end
	-- Re-sample: a player may have died or moved since the start of this tick.
	EnemyService.ForEachLivingPlayer(function(player, px, pz)
		if EnemyBrain.isInsideAttack(attackX, attackZ, radius, px, pz, SIM.PlayerHitRadius) then
			local amount = DamageMath.rollInteger(record.damageMin, record.damageMax, rng:NextNumber())
			CharacterService.ApplyDamage(player, amount)
		end
	end)
end

local context: EnemyBrain.Context = {
	findTarget = findTarget,
	forEachNeighbor = forEachNeighbor,
	clamp = clamp,
	onAttackStarted = onAttackStarted,
	onAttackImpact = onAttackImpact,
	onRangedAttack = onRangedAttack,
}

-- Removes an enemy everywhere (registry, grid, list) and tells clients. Safe to call twice.
local function remove(record: Record, reason: string)
	if not record.alive then
		return
	end
	record.alive = false
	record.brain.state = EnemyBrain.States.Dead -- custom brains are told through OnRemoved
	TargetRegistry.unregister(record.id)
	enemyGrid:remove(record.id)

	local index = indexOf[record.id]
	if index then
		local last = list[#list]
		list[index] = last
		indexOf[last.id] = index
		list[#list] = nil
		indexOf[record.id] = nil
	end
	countByTag[record.tag] = math.max(0, (countByTag[record.tag] or 0) - 1)

	queue({ "D", record.id, reason })
	local info: RemovedInfo = {
		level = record.level,
		xpEligible = record.xpEligible,
		killer = if reason == "Killed" then record.killer else nil,
		typeId = record.typeId,
		experienceMultiplier = record.experienceMultiplier,
	}
	for _, callback in removedCallbacks do
		local ok, err = pcall(callback, record.id, record.tag, reason, info)
		if not ok then
			warn("[EnemyService] removed callback error: " .. tostring(err))
		end
	end
end

local function tick(dt: number)
	samplePlayers()
	-- Backwards: an enemy removed during the loop is swapped with one already processed.
	for index = #list, 1, -1 do
		local record = list[index]
		if record and record.alive then
			local brain = record.brain
			local custom = record.custom
			if custom then
				custom(brain, dt, findTargetAt, clamp)
			else
				EnemyBrain.step(brain, dt, context)
			end
			enemyGrid:update(record.id, brain.x, brain.z)
			TargetRegistry.updatePosition(record.id, brain.x, brain.z)
		end
	end
end

local function sendSnapshots(now: number)
	table.clear(snapshotEntries)
	for _, record in list do
		local brain = record.brain
		local yawQ = EnemySnapshot.quantizeYaw(brain.yaw)
		local moved = math.abs(brain.x - record.sentX) > MOVE_EPSILON or math.abs(brain.z - record.sentZ) > MOVE_EPSILON
		if
			moved
			or yawQ ~= record.sentYaw
			or brain.state ~= record.sentState
			or now - record.sentAt >= SIM.KeyframeInterval
		then
			record.sentX, record.sentZ, record.sentYaw, record.sentState, record.sentAt =
				brain.x, brain.z, yawQ, brain.state, now
			table.insert(
				snapshotEntries,
				{ id = record.id, x = brain.x, z = brain.z, yaw = brain.yaw, state = brain.state }
			)
		end
	end
	if #snapshotEntries == 0 then
		return
	end
	snapshotSeq += 1
	for _, packet in EnemySnapshot.encodeChunked(snapshotSeq, snapshotEntries, SIM.MaxEntriesPerPacket) do
		snapshotRemote:FireAllClients(packet)
		statWindow.bytes += buffer.len(packet)
		statWindow.packets += 1
	end
end

local function flushOutbox()
	if #outbox == 0 then
		return
	end
	local batch = outbox
	outbox = {}
	statWindow.batches += 1
	statWindow.messages += #batch
	eventsRemote:FireAllClients(batch)
end

local function updateStats(now: number)
	local elapsed = now - statWindow.startedAt
	if elapsed < 1 then
		return
	end
	stats.simMs = if statWindow.ticks > 0 then statWindow.simTime / statWindow.ticks * 1000 else 0
	stats.simMsMax = statWindow.simMax * 1000
	stats.ticksPerSecond = statWindow.ticks / elapsed
	stats.queryMs = if statWindow.ticks > 0 then statWindow.queryTime / statWindow.ticks * 1000 else 0
	stats.snapshotBytesPerSecond = statWindow.bytes / elapsed
	stats.packetsPerSecond = statWindow.packets / elapsed
	stats.eventBatchesPerSecond = statWindow.batches / elapsed
	stats.eventMessagesPerSecond = statWindow.messages / elapsed
	statWindow.simTime, statWindow.simMax, statWindow.ticks, statWindow.queryTime = 0, 0, 0, 0
	statWindow.bytes, statWindow.packets, statWindow.batches, statWindow.messages = 0, 0, 0, 0
	statWindow.startedAt = now

	-- Studio only: publish for the dev panel's performance readout.
	if RunService:IsStudio() then
		local stateObject = ReplicatedStorage:FindFirstChild("EncounterState")
		if stateObject then
			stateObject:SetAttribute("DevEnemies", #list)
			stateObject:SetAttribute("DevSimMs", math.floor(stats.simMs * 1000 + 0.5) / 1000)
			stateObject:SetAttribute("DevSnapshotKBps", math.floor(stats.snapshotBytesPerSecond / 102.4 + 0.5) / 10)
			stateObject:SetAttribute("DevPacketsPerSec", math.floor(stats.packetsPerSecond + 0.5))
		end
	end
end

local function onHeartbeat(dt: number)
	local now = os.clock()
	tickAccumulator = math.min(tickAccumulator + dt, TICK * MAX_TICKS_PER_FRAME)
	while tickAccumulator >= TICK do
		tickAccumulator -= TICK
		if #list > 0 then
			local started = os.clock()
			tick(TICK)
			local elapsed = os.clock() - started
			statWindow.simTime += elapsed
			statWindow.simMax = math.max(statWindow.simMax, elapsed)
			statWindow.ticks += 1
			local observer = tickObserver
			if observer then
				observer(elapsed)
			end
		end
	end

	snapshotAccumulator += dt
	if snapshotAccumulator >= SNAPSHOT_INTERVAL then
		snapshotAccumulator = math.min(snapshotAccumulator - SNAPSHOT_INTERVAL, SNAPSHOT_INTERVAL)
		sendSnapshots(now)
	end

	flushOutbox()
	updateStats(now)
end

local function onSyncRequest(player: Player)
	if not syncLimiter:allow(player) then
		return
	end
	local records = table.create(#list)
	for _, record in list do
		table.insert(records, spawnMessage(record))
	end
	eventsRemote:FireClient(player, { { "Y", records } })
end

function EnemyService.Init()
	for id, def in EnemiesConfig.Definitions do
		assert(def.id == id, "Enemy definition id mismatch: " .. id)
		assert(def.maxHealth > 0 and def.damage.max >= def.damage.min, "Invalid enemy definition: " .. id)
	end
	assert(
		EnemySnapshot.packetSize(SIM.MaxEntriesPerPacket) <= 900,
		"Enemy snapshot packets would exceed the unreliable payload limit"
	)
	eventsRemote = Net.event("EnemyEvents")
	snapshotRemote = Net.unreliableEvent("EnemySnapshot")
	Net.event("EnemySyncRequest").OnServerEvent:Connect(onSyncRequest)
end

function EnemyService.Start()
	RunService.Heartbeat:Connect(onHeartbeat)
	Players.PlayerRemoving:Connect(function(player)
		syncLimiter:remove(player)
	end)
end

--[[
	Spawns an enemy of typeId at (x, z) on the arena floor. tag groups enemies (e.g. "Wave",
	"Dev") for counting and clearing. options.level scales health/damage (Config Enemies.Scaling);
	options.xpEligible marks it as an XP source (default false – explicit opt-in).
	Returns the enemy id, or nil at the MaxEnemies cap.
]]
function EnemyService.Spawn(typeId: string, x: number, z: number, tag: string, options: SpawnOptions?): number?
	local def = EnemiesConfig.Definitions[typeId]
	assert(def, "Unknown enemy type: " .. typeId)
	if #list >= SIM.MaxEnemies then
		return nil
	end
	local custom = customBrains[def.attackKind]
	if custom and not (options and options.createBrain) then
		error("EnemyService.Spawn: " .. typeId .. " needs options.createBrain")
	end
	x, z = clamp(x, z)
	local id = TargetRegistry.allocateId()
	-- Face the arena centre while rising from the ground.
	local yaw = if options
			and options.faceX
			and options.faceZ
		then EnemyBrain.yawFromDirection(options.faceX, options.faceZ)
		else EnemyBrain.yawFromDirection(-x, -z)
	local brain: EnemyBrain.Enemy = if custom
			and options
			and options.createBrain
		then options.createBrain(id, x, z, yaw)
		else EnemyBrain.new(id, def, x, z, yaw)
	if not custom and options and options.emergeTime then
		brain.stateElapsed = math.max(0, def.spawnTime - math.max(0, options.emergeTime))
	end
	local centerY = ArenaConfig.FloorY + def.height / 2
	local scaling = EnemiesConfig.Scaling
	local level = EnemyScaling.clampLevel(scaling, if options and options.level then options.level else def.level)
	-- Stats are authored at def.level: scale only by the levels above it (never twice).
	local scaleLevel = EnemyScaling.relativeLevel(scaling, level, def.level)
	local maxHealth = EnemyScaling.health(scaling, def.maxHealth, scaleLevel)
	local damageMin, damageMax = EnemyScaling.damage(scaling, def.damage.min, def.damage.max, scaleLevel)

	local record: Record
	local target: TargetRegistry.Target = {
		id = id,
		faction = TargetRegistry.Factions.Enemies,
		radius = def.radius,
		height = def.height,
		getPosition = function()
			return Vector3.new(brain.x, centerY, brain.z)
		end,
		isAlive = function()
			return record.alive and EnemyBrain.isTargetable(brain)
		end,
		applyDamage = function(info)
			if not record.alive or not EnemyBrain.isTargetable(brain) then
				return { applied = 0, killed = false }
			end
			local before = record.health
			record.health = math.max(0, before - info.amount)
			if record.health <= 0 then
				record.killer = info.sourcePlayer
				remove(record, "Killed") -- guarded: runs once, so XP is awarded once
				return { applied = before, killed = true }
			end
			queue({ "H", id, record.health })
			local onHealthChanged = record.onHealthChanged
			if onHealthChanged then
				onHealthChanged(id, record.health, record.maxHealth)
			end
			return { applied = before - record.health, killed = false }
		end,
	}
	record = {
		id = id,
		typeId = typeId,
		def = def,
		brain = brain,
		target = target,
		health = maxHealth,
		maxHealth = maxHealth,
		damageMin = damageMin,
		damageMax = damageMax,
		level = level,
		xpEligible = if options and options.xpEligible ~= nil then options.xpEligible else false,
		experienceMultiplier = if options and options.experienceMultiplier then options.experienceMultiplier else 1,
		onHealthChanged = if options then options.onHealthChanged else nil,
		custom = custom,
		killer = nil,
		alive = true,
		tag = tag,
		centerY = centerY,
		sentX = x,
		sentZ = z,
		sentYaw = EnemySnapshot.quantizeYaw(yaw),
		sentState = brain.state,
		sentAt = os.clock(),
	}

	TargetRegistry.register(target)
	enemyGrid:update(id, x, z)
	table.insert(list, record)
	indexOf[id] = #list
	countByTag[tag] = (countByTag[tag] or 0) + 1
	queue(spawnMessage(record))
	return id
end

-- Removes every enemy (optionally only those with tag). reason is sent to clients.
function EnemyService.Clear(tag: string?, reason: string?)
	for index = #list, 1, -1 do
		local record = list[index]
		if record and (tag == nil or record.tag == tag) then
			remove(record, reason or "Cleared")
		end
	end
end

function EnemyService.GetCount(tag: string?): number
	if tag then
		return countByTag[tag] or 0
	end
	return #list
end

-- M8: registers the step function for enemies with this attackKind (e.g. "Boss").
function EnemyService.RegisterBrain(attackKind: string, step: CustomStep)
	assert(customBrains[attackKind] == nil, "Brain already registered: " .. attackKind)
	customBrains[attackKind] = step
end

-- Queues a reliable EnemyEvents message for every client (sent with this frame's batch).
function EnemyService.Broadcast(message: { any })
	queue(message)
end

-- Calls callback(player, x, z) for every living player with a character root (current positions).
function EnemyService.ForEachLivingPlayer(callback: (Player, number, number) -> ())
	for _, player in Players:GetPlayers() do
		if CharacterService.IsAlive(player) then
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if root and root:IsA("BasePart") then
				local p = root.Position
				callback(player, p.X, p.Z)
			end
		end
	end
end

-- Health of a living enemy: (health, maxHealth), or nil if it does not exist.
function EnemyService.GetHealth(id: number): (number?, number?)
	local index = indexOf[id]
	local record = index and list[index]
	if not record or not record.alive then
		return nil, nil
	end
	return record.health, record.maxHealth
end

-- Level and scaled damage range of a living enemy (bosses scale their attacks with it).
function EnemyService.GetLevel(id: number): number?
	local index = indexOf[id]
	local record = index and list[index]
	return if record and record.alive then record.level else nil
end

--[[
	Studio/test: sets a living enemy's health (whole number, clamped to 1..max – never kills, so
	no XP can be produced). Runs the same health-changed path as damage (boss phases).
]]
function EnemyService.SetHealth(id: number, health: number): boolean
	local index = indexOf[id]
	local record = index and list[index]
	if not record or not record.alive or health ~= health then
		return false
	end
	record.health = math.clamp(math.floor(health + 0.5), 1, record.maxHealth)
	queue({ "H", id, record.health })
	local onHealthChanged = record.onHealthChanged
	if onHealthChanged then
		onHealthChanged(id, record.health, record.maxHealth)
	end
	return true
end

--[[
	Fires an enemy projectile (Config/Enemies.Projectiles[projectileId]) for a living enemy:
	faction "Enemies", pre-rolled damage, same hit rules as Infernal Imp fireballs.
]]
function EnemyService.FireProjectile(
	sourceId: number,
	projectileId: string,
	origin: Vector3,
	direction: Vector3,
	damage: number
): number?
	local index = indexOf[sourceId]
	local record = index and list[index]
	local spec = EnemiesConfig.Projectiles[projectileId]
	if not record or not record.alive or not spec then
		return nil
	end
	return ProjectileService.Spawn({
		owner = nil,
		ownerFaction = TargetRegistry.Factions.Enemies,
		skillId = projectileId,
		sourceId = sourceId,
		damage = damage,
		castSeq = 0,
		origin = origin,
		direction = direction,
		speed = spec.speed,
		maxDistance = spec.maxDistance,
		radius = spec.radius,
		pierce = 0,
		onHit = onProjectileHit,
	})
end

function EnemyService.GetCapacity(): number
	return math.max(0, SIM.MaxEnemies - #list)
end

-- Registers a callback for every removed enemy (killed or cleared).
function EnemyService.OnRemoved(callback: RemovedCallback)
	table.insert(removedCallbacks, callback)
end

function EnemyService.GetStats(): typeof(stats)
	return stats
end

-- Studio profiler: time neighbour queries and observe every tick's duration (seconds).
function EnemyService.SetProfiling(enabled: boolean, observer: ((number) -> ())?)
	profiling = enabled and RunService:IsStudio()
	tickObserver = if profiling then observer else nil
end

-- Studio diagnostics: alive enemies per tag (copy).
function EnemyService.GetCountsByTag(): { [string]: number }
	return table.clone(countByTag)
end

return EnemyService
