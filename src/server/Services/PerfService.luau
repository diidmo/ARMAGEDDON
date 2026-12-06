--!strict
--[[
	PerfService – STUDIO ONLY server performance sampling (M10). Inert in a published game.

	Once per Config/Benchmark.PublishInterval it gathers server numbers and publishes them as one
	JSON attribute ("Server") on ReplicatedStorage.DevPerf for the client performance panel.
	Every value is labelled by how it is obtained:
	  MEASURED  timed or counted by our code (os.clock around the simulation, payload bytes, …)
	  ENGINE    read from Roblox's Stats service / gcinfo (engine-reported; in Studio Play Solo the
	            server and client run in one process, so memory figures include both)
	Overhead: a few os.clock calls per tick, one small table per second; neighbour-query timing
	adds two os.clock calls per enemy per tick (Studio only).

	Capture API (used by BenchmarkService): BeginCapture() starts recording every enemy tick
	duration and per-second samples; EndCapture() returns them.
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Stats = game:GetService("Stats")

local BenchmarkConfig = require(ReplicatedStorage.Shared.Config.Benchmark)
local CombatConfig = require(ReplicatedStorage.Shared.Config.Combat)
local EnemiesConfig = require(ReplicatedStorage.Shared.Config.Enemies)
local PerfMath = require(ReplicatedStorage.Shared.Util.PerfMath)
local DamageFeedback = require(script.Parent.Parent.Combat.DamageFeedback)
local TargetRegistry = require(script.Parent.Parent.Combat.TargetRegistry)
local BeamService = require(script.Parent.BeamService)
local BossService = require(script.Parent.BossService)
local EnemyService = require(script.Parent.EnemyService)
local ProjectileService = require(script.Parent.ProjectileService)

export type Sample = { [string]: any }
export type Capture = {
	ticks: { number }, -- enemy tick durations (ms)
	seconds: { Sample }, -- one sample per publish interval
	startedAt: number,
}

local PerfService = {}

local folder: Folder? = nil
local tickRing = PerfMath.newRing(EnemiesConfig.Simulation.TickRate * 5) -- last ~5 s of ticks (ms)
local capture: Capture? = nil
local lastDamage = { entries = 0, batches = 0, at = os.clock() }
local latest: Sample = {}

local function engine(read: () -> number): number?
	local ok, value = pcall(read)
	return if ok and type(value) == "number" then value else nil
end

local function round(value: number, digits: number): number
	local scale = 10 ^ digits
	return math.floor(value * scale + 0.5) / scale
end

-- One snapshot of every server number (also used for lifecycle samples).
function PerfService.Sample(): Sample
	local enemy = EnemyService.GetStats()
	local projectile = ProjectileService.GetStats()
	local tickSummary = PerfMath.summarize(PerfMath.values(tickRing))
	local entries, batches, dropped, waiting = DamageFeedback.GetCounters()
	local now = os.clock()
	local span = math.max(1e-3, now - lastDamage.at)
	local damageEntriesPerSecond = (entries - lastDamage.entries) / span
	local damageBatchesPerSecond = (batches - lastDamage.batches) / span
	lastDamage.entries, lastDamage.batches, lastDamage.at = entries, batches, now

	return {
		players = #Players:GetPlayers(),
		enemies = EnemyService.GetCount(),
		enemyCap = EnemiesConfig.Simulation.MaxEnemies,
		byTag = EnemyService.GetCountsByTag(),
		projectiles = ProjectileService.GetActiveCount(),
		projectilesEnemy = ProjectileService.GetActiveCount(TargetRegistry.Factions.Enemies),
		projectileCap = CombatConfig.MaxProjectilesTotal,
		enemyProjectileCap = CombatConfig.MaxEnemyProjectiles,
		targets = TargetRegistry.count(),
		beamsPending = BeamService.GetPendingCount(),
		summonsPending = BossService.GetPendingSummonCount(),
		-- MEASURED
		simMs = round(enemy.simMs, 3),
		simMsMax = round(enemy.simMsMax, 3),
		simP95 = round(tickSummary.p95, 3),
		simP99 = round(tickSummary.p99, 3),
		ticksPerSecond = round(enemy.ticksPerSecond, 1),
		tickRateTarget = EnemiesConfig.Simulation.TickRate,
		queryMs = round(enemy.queryMs, 3),
		projectileMs = round(projectile.stepMs, 3),
		projectileMsMax = round(projectile.stepMsMax, 3),
		snapshotKBps = round(enemy.snapshotBytesPerSecond / 1024, 2),
		snapshotPacketsPerSecond = round(enemy.packetsPerSecond, 1),
		eventBatchesPerSecond = round(enemy.eventBatchesPerSecond, 1),
		eventMessagesPerSecond = round(enemy.eventMessagesPerSecond, 1),
		projectileEventsPerSecond = round(projectile.spawnsPerSecond + projectile.endsPerSecond, 1),
		damageEntriesPerSecond = round(damageEntriesPerSecond, 1),
		damageBatchesPerSecond = round(damageBatchesPerSecond, 1),
		damageDropped = dropped,
		damageWaiting = waiting,
		-- ENGINE
		memoryMb = engine(function()
			return Stats:GetTotalMemoryUsageMb()
		end),
		luaHeapKb = engine(function()
			return collectgarbage("count")
		end),
		instances = engine(function()
			return (Stats :: any).InstanceCount
		end),
		dataSendKbps = engine(function()
			return (Stats :: any).DataSendKbps
		end),
		heartbeatMs = engine(function()
			return (Stats :: any).HeartbeatTimeMs
		end),
	}
end

-- Benchmark / lifecycle state for clients: a JSON attribute on DevPerf, published at once.
function PerfService.SetExtra(key: string, value: any)
	local target = folder
	if target then
		-- publish immediately so clients see state changes without waiting a second
		target:SetAttribute(key, if value == nil then nil else HttpService:JSONEncode(value))
	end
end

function PerfService.GetLatest(): Sample
	return latest
end

function PerfService.BeginCapture()
	capture = { ticks = {}, seconds = {}, startedAt = os.clock() }
end

function PerfService.EndCapture(): Capture?
	local result = capture
	capture = nil
	return result
end

local function onTick(seconds: number)
	local ms = seconds * 1000
	PerfMath.push(tickRing, ms)
	local active = capture
	if active and #active.ticks < 100000 then
		table.insert(active.ticks, ms)
	end
end

function PerfService.Init()
	if not RunService:IsStudio() then
		return
	end
	local created = Instance.new("Folder")
	created.Name = "DevPerf"
	created.Parent = ReplicatedStorage
	folder = created
	EnemyService.SetProfiling(true, onTick)
end

function PerfService.Start()
	if not RunService:IsStudio() then
		return
	end
	task.spawn(function()
		while true do
			task.wait(BenchmarkConfig.PublishInterval)
			local sample = PerfService.Sample()
			latest = sample
			local active = capture
			if active then
				table.insert(active.seconds, sample)
			end
			local target = folder
			if target then
				target:SetAttribute("Server", HttpService:JSONEncode(sample))
			end
		end
	end)
end

return PerfService
