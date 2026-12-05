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
export type RemovedInfo = { level: number, xpEligible: boolean, killer: Player?, typeId: string }
export type RemovedCallback = (id: number, tag: string, reason: string, info: RemovedInfo) -> ()

-- Options for Spawn(): monster level (scales health/damage) and XP eligibility.
export type SpawnOptions = { level: number?, xpEligible: boolean? }

local EnemyService = {}

local rng = Random.new()
local list: { Record } = {}
local indexOf: { [number]: number } = {}
local countByTag: { [string]: number } = {}
local enemyGrid = SpatialGrid.new(SIM.GridCellSize)
local outbox: { any } = {}
local removedCallbacks: { RemovedCallback } = {}
local playerSamples: { PlayerSample } = {}
local snapshotEntries: { EnemySnapshot.Entry } = {}
local snapshotSeq = 0
local tickAccumulator = 0
local snapshotAccumulator = 0
local syncLimiter = RateLimiter.new(1, 1 / SIM.SyncRequestCooldown)

local eventsRemote: RemoteEvent
local snapshotRemote: UnreliableRemoteEvent

-- Performance numbers for the Studio dev overlay (averaged over ~1 second).
local stats = { simMs = 0, snapshotBytesPerSecond = 0, packetsPerSecond = 0 }
local statWindow = { simTime = 0, ticks = 0, bytes = 0, packets = 0, startedAt = os.clock() }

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

local function forEachNeighbor(enemy: EnemyBrain.Enemy, radius: number, callback: (number, number) -> ())
	enemyGrid:query(enemy.x, enemy.z, radius, function(id, ox, oz)
		if id ~= enemy.id then
			callback(ox, oz)
		end
	end)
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
	for _, player in Players:GetPlayers() do
		if CharacterService.IsAlive(player) then
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if root and root:IsA("BasePart") then
				local p = root.Position
				if EnemyBrain.isInsideAttack(attackX, attackZ, radius, p.X, p.Z, SIM.PlayerHitRadius) then
					local amount = DamageMath.rollInteger(record.damageMin, record.damageMax, rng:NextNumber())
					CharacterService.ApplyDamage(player, amount)
				end
			end
		end
	end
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
	EnemyBrain.kill(record.brain)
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
			EnemyBrain.step(brain, dt, context)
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
	eventsRemote:FireAllClients(batch)
end

local function updateStats(now: number)
	local elapsed = now - statWindow.startedAt
	if elapsed < 1 then
		return
	end
	stats.simMs = if statWindow.ticks > 0 then statWindow.simTime / statWindow.ticks * 1000 else 0
	stats.snapshotBytesPerSecond = statWindow.bytes / elapsed
	stats.packetsPerSecond = statWindow.packets / elapsed
	statWindow.simTime, statWindow.ticks, statWindow.bytes, statWindow.packets = 0, 0, 0, 0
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
			statWindow.simTime += os.clock() - started
			statWindow.ticks += 1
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
	x, z = clamp(x, z)
	local id = TargetRegistry.allocateId()
	-- Face the arena centre while rising from the ground.
	local yaw = EnemyBrain.yawFromDirection(-x, -z)
	local brain = EnemyBrain.new(id, def, x, z, yaw)
	local centerY = ArenaConfig.FloorY + def.height / 2
	local scaling = EnemiesConfig.Scaling
	local level = EnemyScaling.clampLevel(scaling, if options then options.level else def.level)
	local maxHealth = EnemyScaling.health(scaling, def.maxHealth, level)
	local damageMin, damageMax = EnemyScaling.damage(scaling, def.damage.min, def.damage.max, level)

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

function EnemyService.GetCapacity(): number
	return math.max(0, SIM.MaxEnemies - #list)
end

-- Registers a callback for every removed enemy (killed or cleared).
function EnemyService.OnRemoved(callback: RemovedCallback)
	table.insert(removedCallbacks, callback)
end

function EnemyService.GetStats(): { simMs: number, snapshotBytesPerSecond: number, packetsPerSecond: number }
	return stats
end

return EnemyService
