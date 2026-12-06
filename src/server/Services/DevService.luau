--!strict
--[[
	DevService – STUDIO ONLY developer test commands.

	In a published game RunService:IsStudio() is false, so this service does nothing:
	the DevCommand RemoteEvent is never created and no handler exists.
	In Studio, commands are whitelisted by id (src/shared/DevCommands) and only affect the
	player who sent them.
	P2.1: commands may carry ONE argument, validated by DevCommands.check (dropdown options or
	a whole number in range). Studio-only RemoteFunctions (Item Inspector) are registered with
	RegisterFunction and created in the same Studio-only folder.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local DevCommands = require(ReplicatedStorage.Shared.DevCommands)
local ArenaConfig = require(ReplicatedStorage.Shared.Config.Arena)
local DebugConfig = require(ReplicatedStorage.Shared.Config.Debug)
local SkillModifiers = require(script.Parent.Parent.Combat.SkillModifiers)
local CharacterService = require(script.Parent.CharacterService)
local ArenaService = require(script.Parent.ArenaService)
local BossService = require(script.Parent.BossService)
local WaveMath = require(ReplicatedStorage.Shared.Util.WaveMath)
local TargetRegistry = require(script.Parent.Parent.Combat.TargetRegistry)
local EnemyService = require(script.Parent.EnemyService)
local MovementService = require(script.Parent.MovementService)
local ProjectileService = require(script.Parent.ProjectileService)
local ProgressionService = require(script.Parent.ProgressionService)
local TrainingDummyService = require(script.Parent.TrainingDummyService)
local WaveService = require(script.Parent.WaveService)

local REMOTE_FOLDER_NAME = "DevRemotes"
local REMOTE_NAME = "DevCommand"
local MIN_SECONDS_BETWEEN_COMMANDS = 0.1

local DevService = {}

-- Dev-spawned enemies are tagged "Dev": they do not count towards the wave and are not
-- removed by a wave reset. Respects the EnemyService MaxEnemies cap.
-- M6: they use the current wave's monster level and award no XP unless
-- Config/Debug.DevEnemiesAwardXp is true.
-- M7: any enemy type list (spread evenly with WaveMath.spawnOrder).
local function spawnEnemies(counts: { WaveMath.TypeCount })
	local order = WaveMath.spawnOrder(counts)
	local spawned = 0
	local options = { level = WaveService.GetMonsterLevel(), xpEligible = DebugConfig.DevEnemiesAwardXp }
	for _, typeId in order do
		local x, z = ArenaService.PickSpawnPosition()
		if EnemyService.Spawn(typeId, x, z, "Dev", options) then
			spawned += 1
		end
	end
	if spawned < #order then
		print(string.format("[DevService] Enemy cap reached: spawned %d of %d", spawned, #order))
	end
	print(
		string.format(
			"[DevService] Spawned %d (level %d, XP %s). Enemies alive: %d",
			spawned,
			options.level,
			if options.xpEligible then "ON" else "OFF",
			EnemyService.GetCount()
		)
	)
end

local function spawnDemons(count: number)
	spawnEnemies({ { id = ArenaConfig.Waves.EnemyId, count = count } })
end

-- M8: boss test helpers. Every command checks for an active boss and reports what happened.
local function bossCommand(label: string, action: () -> boolean)
	if not BossService.IsActive() then
		print("[DevService] " .. label .. ": no active boss (use Spawn Gatekeeper first)")
		return
	end
	print("[DevService] " .. label .. ": " .. (if action() then "OK" else "refused"))
end

local function setBossHp(fraction: number)
	bossCommand(string.format("Set Boss HP %d%%", fraction * 100), function()
		return BossService.SetHealthFraction(fraction)
	end)
end

local function forceAttack(attackId: string)
	bossCommand("Force " .. attackId .. " (runs after the current attack)", function()
		return BossService.ForceAttack(attackId)
	end)
end

local HANDLERS: { [string]: (Player, any) -> () } = {
	Damage10 = function(player)
		CharacterService.ApplyDamage(player, 10)
	end,
	Damage50 = function(player)
		CharacterService.ApplyDamage(player, 50)
	end,
	SpendMana20 = function(player)
		if not CharacterService.SpendMana(player, 20) then
			print("[DevService] SpendMana20 refused (not enough mana or dead)")
		end
	end,
	DrainMana = function(player)
		local resources = CharacterService.GetResources(player)
		if resources then
			CharacterService.SpendMana(player, resources.mana)
		end
	end,
	Kill = function(player)
		CharacterService.Kill(player)
	end,
	RestoreFull = function(player)
		CharacterService.RestoreFull(player)
	end,
	SpawnDummies = function()
		TrainingDummyService.SpawnAll()
	end,
	ResetDummies = function()
		TrainingDummyService.ResetAll()
	end,
	Spawn25 = function()
		spawnDemons(25)
	end,
	Spawn50 = function()
		spawnDemons(50)
	end,
	Spawn100 = function()
		spawnDemons(100)
	end,
	ClearEnemies = function()
		EnemyService.Clear(nil, "Cleared")
		ProjectileService.ClearFaction(TargetRegistry.Factions.Enemies, "Expired")
	end,
	-- M7
	SpawnImps10 = function()
		spawnEnemies({ { id = "InfernalImp", count = 10 } })
	end,
	SpawnImps25 = function()
		spawnEnemies({ { id = "InfernalImp", count = 25 } })
	end,
	SpawnMixed = function()
		spawnEnemies(DebugConfig.MixedGroup)
	end,
	ResetDodge = function(player)
		MovementService.ResetDodge(player)
	end,
	RestartEncounter = function()
		WaveService.Restart()
	end,
	ToggleWaves = function()
		local paused = WaveService.TogglePaused()
		print("[DevService] Waves " .. (if paused then "paused" else "resumed"))
	end,
	-- M6 progression (fixed amounts; the server validates and keeps point totals consistent).
	Grant100Xp = function(player)
		ProgressionService.GrantExperience(player, 100)
	end,
	Grant1000Xp = function(player)
		ProgressionService.GrantExperience(player, 1000)
	end,
	GainLevel = function(player)
		ProgressionService.GainLevel(player)
	end,
	SetLevel = function(player, level)
		ProgressionService.SetLevel(player, level)
	end,
	ResetAttributes = function(player)
		ProgressionService.ResetAttributes(player)
	end,
	ResetProgression = function(player)
		ProgressionService.ResetProgression(player)
	end,
	-- M8 boss (Studio only, validated server-side like every dev command)
	SpawnGatekeeper = function()
		-- Dev boss: full encounter flow (intro, HUD, victory) but no boss XP by default.
		WaveService.StartBossEncounter(DebugConfig.DevEnemiesAwardXp)
	end,
	StartBossEncounter = function()
		-- The normal, XP-eligible encounter (same as clearing wave 10).
		WaveService.StartBossEncounter(ArenaConfig.Waves.AwardExperience)
	end,
	BossHp = function(_player, percent)
		setBossHp(percent / 100)
	end,
	ResetBossEncounter = function()
		WaveService.ResetBossEncounter()
	end,
	ForceSlam = function()
		forceAttack("InfernalSlam")
	end,
	ForceCleave = function()
		forceAttack("CrescentCleave")
	end,
	ForceNova = function()
		forceAttack("InfernalNova")
	end,
	ForceSummon = function()
		bossCommand("Force Summon Legion", BossService.ForceSummon)
	end,
	SummonNearWall = function()
		bossCommand("Summon Legion Near Wall", function()
			return BossService.DevMoveNearWall(false) and BossService.ForceSummon()
		end)
	end,
	SummonInCorner = function()
		bossCommand("Summon Legion In Corner", function()
			return BossService.DevMoveNearWall(true) and BossService.ForceSummon()
		end)
	end,
	SummonRepeat3 = function()
		bossCommand("Summon Legion x3 (summon cap still applies)", function()
			return BossService.ForceSummons(3) > 0
		end)
	end,
	TestWave = function(_player, wave)
		WaveService.SetTestWave(wave)
	end,
}

local lastCommandTime: { [Player]: number } = {}

-- Studio-only Flame of Judgment modifier presets (Config/Debug.SkillModifierTests).
local modifierTests = DebugConfig.SkillModifierTests
HANDLERS.FoJPreset = function(player, presetId)
	local fields = modifierTests.Presets[presetId]
	if fields then
		SkillModifiers.SetTestFields(player, modifierTests.SkillId, fields)
		local current = SkillModifiers.Get(player, modifierTests.SkillId)
		local parts = {}
		for key, value in current or {} do
			table.insert(parts, key .. "=" .. tostring(value))
		end
		print("[DevService] FoJ test modifiers: " .. (if #parts > 0 then table.concat(parts, ", ") else "none"))
	end
end

-- M10: other Studio-only services (BenchmarkService) add their command handlers here.
-- Must be called before DevService.Init (SERVICE_ORDER).
function DevService.RegisterHandler(id: string, handler: (Player, any) -> ())
	assert(HANDLERS[id] == nil, "DevService: duplicate handler " .. id)
	HANDLERS[id] = handler
end

-- P2.1: Studio-only RemoteFunctions (e.g. the Item Inspector). The handler receives the player
-- and ONE request value and must validate it; it returns a plain table.
local FUNCTIONS: { [string]: (Player, any) -> any } = {}
local lastInvokeTime: { [Player]: number } = {}

function DevService.RegisterFunction(name: string, handler: (Player, any) -> any)
	assert(FUNCTIONS[name] == nil, "DevService: duplicate function " .. name)
	FUNCTIONS[name] = handler
end

function DevService.Init()
	-- Every listed server command must have a handler (catches typos early).
	for _, command in DevCommands.List do
		assert(command.client or HANDLERS[command.id], "DevService: no handler for dev command " .. command.id)
	end
end

function DevService.Start()
	if not RunService:IsStudio() then
		return
	end

	local folder = Instance.new("Folder")
	folder.Name = REMOTE_FOLDER_NAME
	local remote = Instance.new("RemoteEvent")
	remote.Name = REMOTE_NAME
	remote.Parent = folder
	folder.Parent = ReplicatedStorage

	remote.OnServerEvent:Connect(function(player: Player, commandId: unknown, arg: unknown)
		if not RunService:IsStudio() then
			return
		end
		local command, value = DevCommands.check(commandId, arg)
		local handler = command and HANDLERS[command.id]
		if not command or not handler then
			return
		end
		local now = os.clock()
		if now - (lastCommandTime[player] or 0) < MIN_SECONDS_BETWEEN_COMMANDS then
			return
		end
		lastCommandTime[player] = now

		handler(player, value)
		print(
			string.format(
				"[DevService] %s ran %s%s",
				player.Name,
				command.id,
				if value ~= nil then " (" .. tostring(value) .. ")" else ""
			)
		)
	end)

	for name, handler in FUNCTIONS do
		local fn = Instance.new("RemoteFunction")
		fn.Name = name
		fn.OnServerInvoke = function(player: Player, request: unknown): any
			if not RunService:IsStudio() then
				return { ok = false, error = "Studio only" }
			end
			local now = os.clock()
			if now - (lastInvokeTime[player] or 0) < MIN_SECONDS_BETWEEN_COMMANDS then
				return { ok = false, error = "too many requests" }
			end
			lastInvokeTime[player] = now
			local ok, result = pcall(handler, player, request)
			if not ok then
				warn("[DevService] " .. name .. " failed: " .. tostring(result))
				return { ok = false, error = "server error (see Output)" }
			end
			return result
		end
		fn.Parent = folder
	end

	game:GetService("Players").PlayerRemoving:Connect(function(player)
		lastCommandTime[player] = nil
		lastInvokeTime[player] = nil
	end)
	print("[DevService] Studio-only developer commands enabled")
end

return DevService
