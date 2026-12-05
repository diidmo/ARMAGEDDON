--!strict
--[[
	WaveService – Infernal Arena wave encounter (M4, temporary rules [Preliminary]).

	States:
	  Waiting    no living player in the arena (nothing spawns)
	  Countdown  next wave starts at CountdownEnd (server time)
	  Active     the wave's enemies are spawning / alive
	  Paused     Studio dev toggle: no countdown, no spawning (for performance tests)

	Wave n has BaseEnemies + (n - 1) * EnemiesPerWave enemies (wave 10 = 50). They spawn in
	batches at the portals, never more than MaxActiveWaveEnemies alive at once; the rest queue.
	The next wave starts WaveDelay seconds after a wave is cleared.

	Temporary rule: when every player is dead, the encounter resets (wave enemies removed);
	wave 1 starts again RestartDelay seconds after a player is alive.

	Replicated through attributes on ReplicatedStorage.EncounterState (Configuration):
	  State (string), Wave (number), Remaining (number), Total (number), CountdownEnd (number,
	  workspace:GetServerTimeNow() seconds).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.Arena)
local EnemiesConfig = require(ReplicatedStorage.Shared.Config.Enemies)
local EnemyScaling = require(ReplicatedStorage.Shared.Util.EnemyScaling)
local WaveMath = require(ReplicatedStorage.Shared.Util.WaveMath)
local TargetRegistry = require(script.Parent.Parent.Combat.TargetRegistry)
local ProjectileService = require(script.Parent.ProjectileService)
local ArenaService = require(script.Parent.ArenaService)
local BeamService = require(script.Parent.BeamService)
local CharacterService = require(script.Parent.CharacterService)
local EnemyService = require(script.Parent.EnemyService)

local WAVES = ArenaConfig.Waves
local TAG = "Wave"
local STATE_OBJECT_NAME = "EncounterState"

local WaveService = {}

local stateObject: Configuration
local state = "Waiting"
local wave = 0
local total = 0
local queued = 0 -- wave enemies not spawned yet
local spawnQueue: { string } = {} -- M7: enemy type of each queued spawn (mixed composition)
local spawnCursor = 0
local countdownEnd = 0
local nextSpawnAt = 0
local hasRun = false -- true once a wave has started (for RestartDelay vs FirstWaveDelay)
local startWaveOffset = 0 -- Studio test: the next started wave is startWaveOffset + 1

local function monsterLevelFor(waveNumber: number): number
	return EnemyScaling.clampLevel(EnemiesConfig.Scaling, waveNumber * WAVES.MonsterLevelPerWave)
end

local function anyPlayerAlive(): boolean
	for _, player in Players:GetPlayers() do
		if CharacterService.IsAlive(player) then
			return true
		end
	end
	return false
end

local function remaining(): number
	return queued + EnemyService.GetCount(TAG)
end

local function publish()
	stateObject:SetAttribute("State", state)
	stateObject:SetAttribute("Wave", wave)
	stateObject:SetAttribute("Remaining", if state == "Active" then remaining() else 0)
	stateObject:SetAttribute("Total", total)
	stateObject:SetAttribute("CountdownEnd", countdownEnd)
	stateObject:SetAttribute("MonsterLevel", monsterLevelFor(math.max(wave, startWaveOffset + 1)))
	stateObject:SetAttribute("NextMonsterLevel", monsterLevelFor(wave + 1))
	stateObject:SetAttribute("StartWave", startWaveOffset + 1)
end

local function startCountdown(delay: number)
	state = "Countdown"
	countdownEnd = workspace:GetServerTimeNow() + delay
	publish()
end

local function reset(newState: string)
	BeamService.CancelAll() -- pending strikes never leak into the reset encounter
	EnemyService.Clear(TAG, "Reset")
	-- M7: enemy projectiles in flight never leak into the reset encounter.
	ProjectileService.ClearFaction(TargetRegistry.Factions.Enemies, "Expired")
	wave, total, queued = startWaveOffset, 0, 0
	table.clear(spawnQueue)
	spawnCursor = 0
	state = newState
	countdownEnd = 0
	publish()
end

local function startWave()
	wave += 1
	hasRun = true
	total = WaveMath.enemiesForWave(WAVES, wave)
	queued = total
	spawnQueue = WaveMath.spawnOrder(WaveMath.composition(WAVES.Composition, wave, total))
	spawnCursor = 0
	state = "Active"
	nextSpawnAt = 0
	publish()
	local parts = {}
	for _, entry in WaveMath.composition(WAVES.Composition, wave, total) do
		table.insert(parts, string.format("%d %s", entry.count, entry.id))
	end
	print(string.format("[WaveService] Wave %d started (%d enemies: %s)", wave, total, table.concat(parts, ", ")))
end

local function spawnBatch(now: number)
	if queued <= 0 or now < nextSpawnAt then
		return
	end
	nextSpawnAt = now + WAVES.SpawnInterval
	local allowance = WaveMath.spawnAllowance(
		queued,
		EnemyService.GetCount(TAG),
		WAVES.MaxActiveWaveEnemies,
		math.min(WAVES.SpawnBatch, EnemyService.GetCapacity())
	)
	for _ = 1, allowance do
		local x, z = ArenaService.PickSpawnPosition()
		local options = { level = monsterLevelFor(wave), xpEligible = WAVES.AwardExperience }
		local typeId = spawnQueue[spawnCursor + 1] or WAVES.EnemyId
		if EnemyService.Spawn(typeId, x, z, TAG, options) then
			queued -= 1
			spawnCursor += 1
		end
	end
	if allowance > 0 then
		publish()
	end
end

local function onHeartbeat()
	if state == "Paused" then
		return
	end
	local alive = anyPlayerAlive()
	if not alive then
		if state ~= "Waiting" then
			print("[WaveService] All players dead – encounter reset")
			reset("Waiting")
		end
		return
	end

	if state == "Waiting" then
		startCountdown(if hasRun then WAVES.RestartDelay else WAVES.FirstWaveDelay)
	elseif state == "Countdown" then
		if workspace:GetServerTimeNow() >= countdownEnd then
			startWave()
		end
	elseif state == "Active" then
		spawnBatch(os.clock())
		if remaining() <= 0 then
			print(string.format("[WaveService] Wave %d cleared", wave))
			startCountdown(WAVES.WaveDelay)
		end
	end
end

function WaveService.Init()
	stateObject = Instance.new("Configuration")
	stateObject.Name = STATE_OBJECT_NAME
	publish()
	stateObject.Parent = ReplicatedStorage
end

function WaveService.Start()
	EnemyService.OnRemoved(function(_id, tag, _reason)
		if tag == TAG and state == "Active" then
			publish()
		end
	end)
	RunService.Heartbeat:Connect(onHeartbeat)
end

-- Monster level of the current (or next) wave; dev-spawned enemies use it too.
function WaveService.GetMonsterLevel(): number
	return monsterLevelFor(math.max(wave, startWaveOffset + 1))
end

--[[
	Studio test: restart the encounter so the next wave is `waveNumber` (monster level follows).
	The offset stays until "Restart Encounter" or another test wave; a death reset also returns
	to this test wave (keeps higher-level testing convenient).
]]
function WaveService.SetTestWave(waveNumber: number)
	startWaveOffset = math.clamp(math.floor(waveNumber), 1, EnemiesConfig.Scaling.MaxLevel) - 1
	reset("Waiting")
	hasRun = false
	if anyPlayerAlive() then
		startCountdown(WAVES.FirstWaveDelay)
	end
end

-- Dev: removes wave enemies and starts again from wave 1 (after FirstWaveDelay).
function WaveService.Restart()
	startWaveOffset = 0
	reset("Waiting")
	hasRun = false
	if anyPlayerAlive() then
		startCountdown(WAVES.FirstWaveDelay)
	end
end

-- Dev: pause/resume the encounter. Pausing removes wave enemies (dev enemies stay).
function WaveService.TogglePaused(): boolean
	if state == "Paused" then
		reset("Waiting")
		hasRun = false
		return false
	end
	reset("Paused")
	return true
end

return WaveService
