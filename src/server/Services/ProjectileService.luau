--!strict
--[[
	ProjectileService – centralized server-side projectile simulation.

	- Projectiles are plain data (no Parts). ONE Heartbeat loop moves all of them.
	- Swept collision every step: the full segment travelled this frame is tested against
	  world geometry (raycast) and nearby registered targets (spatial grid query, then
	  segment vs circle), so fast projectiles cannot tunnel. The earliest hit wins.
	- Each target can be hit at most once per projectile.
	- Ends on: first target hit (pierce 0), world geometry, max distance, or a lifetime cap.
	- Clients get ProjectileSpawned / ProjectileEnded for cosmetic rendering only.
	- Hard limits per player and in total. A leaving player's projectiles are removed.
	- M7: enemy-owned projectiles (owner = nil, ownerFaction = "Enemies", sourceId = enemy id)
	  share this simulation. Faction rules: a projectile never hits its own faction (no demon
	  friendly fire; player bolts never hit players). Enemy projectiles are capped separately
	  (Combat.MaxEnemyProjectiles) and removed by ClearFaction() on encounter resets.
	  A launched projectile keeps flying if its source enemy dies.
	- M10: the active list is a Util/LiveList. A hit callback may remove OTHER projectiles
	  (e.g. a Holy Bolt kills the boss → boss cleanup clears every enemy projectile); removals
	  during the step are only marked and compacted after the loop, so no projectile is skipped,
	  processed twice or indexed after removal. Each projectile ends (event + counters) once.
	  Step time is measured for the Studio profiler.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CombatConfig = require(ReplicatedStorage.Shared.Config.Combat)
local Net = require(ReplicatedStorage.Shared.Net)
local CastMath = require(ReplicatedStorage.Shared.Util.CastMath)
local FactionRules = require(ReplicatedStorage.Shared.Util.FactionRules)
local LiveList = require(ReplicatedStorage.Shared.Util.LiveList)
local TargetRegistry = require(script.Parent.Parent.Combat.TargetRegistry)

-- Folders whose parts never block projectiles (targets are hit through TargetRegistry instead).
local NON_BLOCKING_FOLDERS = { "CombatTargets" }

export type Projectile = {
	id: number,
	owner: Player?,
	ownerUserId: number,
	ownerFaction: string,
	skillId: string,
	sourceId: number?, -- enemy id for enemy projectiles (information only)
	position: Vector3,
	direction: Vector3,
	speed: number,
	maxDistance: number,
	traveled: number,
	radius: number,
	pierceLeft: number,
	damage: number?, -- pre-rolled damage (enemy projectiles)
	hitTargets: { [number]: boolean },
	expiresAt: number,
	onHit: (Projectile, TargetRegistry.Target, Vector3) -> (),
	alive: boolean, -- LiveList flag (false once ended)
}

export type SpawnParams = {
	owner: Player?,
	ownerFaction: string,
	skillId: string,
	sourceId: number?,
	damage: number?, -- pre-rolled damage carried by the projectile (enemy projectiles)
	castSeq: number,
	origin: Vector3,
	direction: Vector3, -- unit vector
	speed: number,
	maxDistance: number,
	radius: number,
	pierce: number,
	onHit: (Projectile, TargetRegistry.Target, Vector3) -> (),
}

local ProjectileService = {}

local active = LiveList.new() :: LiveList.List<Projectile>
local countByOwner: { [Player]: number } = {}
local countByFaction: { [string]: number } = {}
local lastId = 0
local raycastParams = RaycastParams.new()
raycastParams.FilterType = Enum.RaycastFilterType.Exclude
raycastParams.RespectCanCollide = true -- non-collidable decoration does not block

local spawnedEvent: RemoteEvent
local endedEvent: RemoteEvent

-- Studio profiler (averaged over ~1 s).
local stats = { stepMs = 0, stepMsMax = 0, spawnsPerSecond = 0, endsPerSecond = 0 }
local window = { time = 0, steps = 0, max = 0, spawns = 0, ends = 0, startedAt = os.clock() }

local function refreshRaycastFilter()
	local ignore: { Instance } = {}
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(ignore, player.Character)
		end
	end
	for _, name in NON_BLOCKING_FOLDERS do
		local folder = workspace:FindFirstChild(name)
		if folder then
			table.insert(ignore, folder)
		end
	end
	raycastParams.FilterDescendantsInstances = ignore
end

-- Ends a projectile once (safe during the step loop and from hit callbacks).
local function finish(projectile: Projectile, position: Vector3, reason: string)
	if not LiveList.kill(active, projectile) then
		return -- already ended
	end
	window.ends += 1
	local owner = projectile.owner
	if owner and countByOwner[owner] then
		countByOwner[owner] = math.max(0, countByOwner[owner] - 1)
	end
	local faction = projectile.ownerFaction
	countByFaction[faction] = math.max(0, (countByFaction[faction] or 0) - 1)
	endedEvent:FireAllClients(projectile.id, position, reason)
end

-- Candidate targets come from the spatial grid around the segment travelled this step.
local function findTargetHit(projectile: Projectile, p0: Vector3, p1: Vector3): (TargetRegistry.Target?, number)
	local bestTarget: TargetRegistry.Target? = nil
	local bestT = math.huge
	local midX, midZ = (p0.X + p1.X) / 2, (p0.Z + p1.Z) / 2
	local halfLength = (p1 - p0).Magnitude / 2
	TargetRegistry.forEachNear(midX, midZ, halfLength + projectile.radius, function(target)
		if
			not FactionRules.canHit(projectile.ownerFaction, target.faction)
			or projectile.hitTargets[target.id]
			or not target.isAlive()
		then
			return
		end
		local center = target.getPosition()
		if math.abs(p0.Y - center.Y) > target.height / 2 + projectile.radius then
			return
		end
		local t = CastMath.segmentCircleT(p0.X, p0.Z, p1.X, p1.Z, center.X, center.Z, target.radius + projectile.radius)
		if t and t < bestT then
			bestT = t
			bestTarget = target
		end
	end)
	return bestTarget, bestT
end

local function step(dt: number)
	local items = active.items
	if #items == 0 then
		return
	end
	local started = os.clock()
	refreshRaycastFilter()
	local now = started

	LiveList.beginIteration(active)
	-- Projectiles spawned during this step (appended) are first moved next frame.
	for index = 1, #items do
		local projectile = items[index]
		if not projectile.alive then
			continue
		end
		local stepDistance = math.min(projectile.speed * dt, projectile.maxDistance - projectile.traveled)
		local p0 = projectile.position
		local p1 = p0 + projectile.direction * stepDistance

		local worldHit: RaycastResult? = nil
		local worldT = math.huge
		if stepDistance > 0 then
			worldHit = workspace:Raycast(p0, p1 - p0, raycastParams)
			if worldHit then
				worldT = (worldHit.Position - p0).Magnitude / stepDistance
			end
		end

		local target, targetT = findTargetHit(projectile, p0, p1)

		if target and targetT <= worldT then
			local hitPosition = p0:Lerp(p1, targetT)
			projectile.hitTargets[target.id] = true
			local ok, err = pcall(projectile.onHit, projectile, target, hitPosition)
			if not ok then
				warn("[ProjectileService] onHit error: " .. tostring(err))
			end
			if not projectile.alive then
				continue -- removed by the hit callback (e.g. encounter cleanup)
			end
			if projectile.pierceLeft > 0 then
				projectile.pierceLeft -= 1
				projectile.position = p1
				projectile.traveled += stepDistance
			else
				finish(projectile, hitPosition, "Hit")
				continue
			end
		elseif worldHit then
			finish(projectile, worldHit.Position, "Blocked")
			continue
		else
			projectile.position = p1
			projectile.traveled += stepDistance
		end

		if projectile.traveled >= projectile.maxDistance - 1e-6 or now >= projectile.expiresAt then
			finish(projectile, projectile.position, "Expired")
		end
	end
	LiveList.endIteration(active)

	local elapsed = os.clock() - started
	window.time += elapsed
	window.steps += 1
	window.max = math.max(window.max, elapsed)
end

local function updateStats()
	local now = os.clock()
	local span = now - window.startedAt
	if span < 1 then
		return
	end
	stats.stepMs = if window.steps > 0 then window.time / window.steps * 1000 else 0
	stats.stepMsMax = window.max * 1000
	stats.spawnsPerSecond = window.spawns / span
	stats.endsPerSecond = window.ends / span
	window.time, window.steps, window.max, window.spawns, window.ends = 0, 0, 0, 0, 0
	window.startedAt = now
end

function ProjectileService.Init()
	spawnedEvent = Net.event("ProjectileSpawned")
	endedEvent = Net.event("ProjectileEnded")
end

function ProjectileService.Start()
	RunService.Heartbeat:Connect(function(dt)
		step(dt)
		updateStats()
	end)
	Players.PlayerRemoving:Connect(function(player)
		for _, projectile in table.clone(active.items) do
			if projectile.owner == player then
				finish(projectile, projectile.position, "Expired")
			end
		end
		countByOwner[player] = nil
	end)
end

-- Creates a projectile. Returns its id, or nil if a limit was reached.
function ProjectileService.Spawn(params: SpawnParams): number?
	local owner = params.owner
	if active.aliveCount >= CombatConfig.MaxProjectilesTotal then
		return nil
	end
	if owner and (countByOwner[owner] or 0) >= CombatConfig.MaxProjectilesPerPlayer then
		return nil
	end
	if
		params.ownerFaction == TargetRegistry.Factions.Enemies
		and (countByFaction[params.ownerFaction] or 0) >= CombatConfig.MaxEnemyProjectiles
	then
		return nil
	end

	lastId += 1
	local projectile: Projectile = {
		id = lastId,
		owner = owner,
		ownerUserId = if owner then owner.UserId else 0,
		ownerFaction = params.ownerFaction,
		skillId = params.skillId,
		sourceId = params.sourceId,
		damage = params.damage,
		position = params.origin,
		direction = params.direction,
		speed = params.speed,
		maxDistance = params.maxDistance,
		traveled = 0,
		radius = params.radius,
		pierceLeft = params.pierce,
		hitTargets = {},
		expiresAt = os.clock() + params.maxDistance / params.speed + CombatConfig.ProjectileLifetimeGrace,
		onHit = params.onHit,
		alive = true,
	}
	LiveList.add(active, projectile)
	window.spawns += 1
	if owner then
		countByOwner[owner] = (countByOwner[owner] or 0) + 1
	end
	countByFaction[params.ownerFaction] = (countByFaction[params.ownerFaction] or 0) + 1

	spawnedEvent:FireAllClients(
		projectile.id,
		projectile.ownerUserId,
		params.castSeq,
		params.skillId,
		params.origin,
		params.direction,
		params.speed,
		params.maxDistance
	)
	return projectile.id
end

function ProjectileService.GetActiveCount(faction: string?): number
	if faction then
		return countByFaction[faction] or 0
	end
	return active.aliveCount
end

-- Studio profiler: step timing (ms, averaged over ~1 s) and spawn/end rates.
function ProjectileService.GetStats(): { stepMs: number, stepMsMax: number, spawnsPerSecond: number, endsPerSecond: number }
	return stats
end

-- Removes every projectile of a faction (e.g. enemy projectiles on an encounter reset).
function ProjectileService.ClearFaction(faction: string, reason: string?)
	-- Iterate a copy: outside the step loop finish() compacts the live array immediately.
	for _, projectile in table.clone(active.items) do
		if projectile.alive and projectile.ownerFaction == faction then
			finish(projectile, projectile.position, reason or "Expired")
		end
	end
end

return ProjectileService
