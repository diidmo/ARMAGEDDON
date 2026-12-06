--!strict
--[[
	BenchmarkService – STUDIO ONLY repeatable performance benchmarks and the lifecycle (cleanup)
	test (M10). Registers dev-panel commands through DevService; inert in a published game.

	Settings (cycled with dev-panel buttons, printed on every change):
	  Type    Demons / Imps / Mixed (2:1)          Count   50 / 100 / 200 / 400
	  Combat  None / FoJTargets5 / FoJArea300      Window  30 / 60 s

	"Bench: Start" runs:
	  1. prepare – waves paused, all enemies / boss / enemy projectiles / pending beams cleared,
	     the player teleported to the arena centre, made invulnerable and given the FoJ test
	     preset of the Combat setting (Studio-only modifiers – the same as the dev presets);
	  2. spawn – Count enemies of Type, tag "Bench", fixed monster level, deterministic positions
	     (BenchMath.layout with Config/Benchmark.Seed), NEVER XP-eligible;
	  3. warm-up – WarmupSeconds (pools fill, models are created) – not measured;
	  4. measure – Window seconds: every enemy tick timed, one server sample per second; killed
	     benchmark enemies are refilled every RefillInterval (same layout) so the load is
	     constant; Flame of Judgment is auto-cast every AutoCastInterval when Combat ≠ None;
	  5. report – printed to the server Output and published (DevPerf "Bench") so every client
	     prints its own frame-time report for the same window;
	  6. cleanup – everything restored (enemies removed, preset reset, invulnerability off,
	     waves resumed).
	"Bench: Boss Summons" does the same with the Gatekeeper (no XP) and a forced Summon Legion
	every SummonInterval instead of the enemy group.
	"Lifecycle: Run Cleanup Cycles" repeats spawn → combat → boss with phase II/III summons →
	reset for Lifecycle.Cycles cycles and samples counters after each cycle (also on clients).

	Nothing here changes gameplay rules; XP and progression are never touched (bench enemies
	and the bench boss are not XP-eligible).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.Arena)
local BenchmarkConfig = require(ReplicatedStorage.Shared.Config.Benchmark)
local DebugConfig = require(ReplicatedStorage.Shared.Config.Debug)
local BenchMath = require(ReplicatedStorage.Shared.Util.BenchMath)
local PerfMath = require(ReplicatedStorage.Shared.Util.PerfMath)
local SkillModifiers = require(script.Parent.Parent.Combat.SkillModifiers)
local TargetRegistry = require(script.Parent.Parent.Combat.TargetRegistry)
local BeamService = require(script.Parent.BeamService)
local BossService = require(script.Parent.BossService)
local CharacterService = require(script.Parent.CharacterService)
local CombatService = require(script.Parent.CombatService)
local DevService = require(script.Parent.DevService)
local EnemyService = require(script.Parent.EnemyService)
local MovementService = require(script.Parent.MovementService)
local PerfService = require(script.Parent.PerfService)
local ProjectileService = require(script.Parent.ProjectileService)
local WaveService = require(script.Parent.WaveService)

local TAG = "Bench"
local CFG = BenchmarkConfig
local DEMON = ArenaConfig.Waves.EnemyId
local IMP = "InfernalImp"

local BenchmarkService = {}

local settings = {
	type = CFG.Types[3],
	count = CFG.Counts[1],
	combat = CFG.Combat[1],
	window = CFG.Windows[1],
}
local running = false
local token = 0

local function describeSettings(): string
	return string.format(
		"Type %s | Count %d | Combat %s | Window %d s",
		settings.type,
		settings.count,
		settings.combat,
		settings.window
	)
end

local function publishSettings()
	PerfService.SetExtra("BenchSettings", settings)
	print("[Benchmark] Settings: " .. describeSettings())
end

-- Positions and types for the current settings (deterministic).
local function plan(count: number, kind: string): { { id: string, x: number, z: number } }
	local half = ArenaConfig.Size / 2 - ArenaConfig.WalkableInset
	local points = BenchMath.layout(count, CFG.Seed, half, CFG.SpawnMargin, CFG.ClearRadius)
	local types = {}
	for _, entry in BenchMath.composition(kind, count, DEMON, IMP, CFG.MixedImpFraction) do
		for _ = 1, entry.count do
			table.insert(types, entry.id)
		end
	end
	local result = {}
	-- interleave types over positions so imps are spread around the arena
	local stride = math.max(1, #types)
	for index, point in points do
		local typeIndex = ((index - 1) * 7) % stride + 1 -- 7 is coprime with typical counts
		table.insert(result, { id = types[typeIndex] or DEMON, x = point.x, z = point.z })
	end
	return result
end

-- Spawns missing plan entries (alive count per slot is tracked by id).
local function refill(entries: { { id: string, x: number, z: number } }, alive: { [number]: number? })
	for index, entry in entries do
		local id = alive[index]
		if not id or not EnemyService.GetHealth(id) then
			alive[index] = EnemyService.Spawn(entry.id, entry.x, entry.z, TAG, {
				level = CFG.MonsterLevel,
				xpEligible = false,
			})
		end
	end
end

local function clearEncounter()
	BeamService.CancelAll()
	EnemyService.Clear(nil, "Cleared")
	BossService.Despawn("Reset")
	ProjectileService.ClearFaction(TargetRegistry.Factions.Enemies, "Expired")
end

local function applyCombatPreset(player: Player, presetId: string)
	local tests = DebugConfig.SkillModifierTests
	local fields = tests.Presets[presetId] or tests.Presets.FoJBase
	SkillModifiers.SetTestFields(player, tests.SkillId, fields)
end

local function prepare(player: Player, presetId: string)
	WaveService.SetPaused(true)
	clearEncounter()
	MovementService.Teleport(player, CFrame.new(0, ArenaConfig.FloorY + 4, 0))
	CharacterService.SetInvulnerable(player, true)
	CharacterService.RestoreFull(player)
	applyCombatPreset(player, presetId)
end

local function cleanup(player: Player)
	clearEncounter()
	if player.Parent then
		applyCombatPreset(player, "FoJBase")
		CharacterService.SetInvulnerable(player, false)
		CharacterService.RestoreFull(player)
	end
	WaveService.SetPaused(false)
	running = false
end

local function autoCast(player: Player)
	if player.Parent and CharacterService.IsAlive(player) then
		CharacterService.RestoreFull(player) -- mana for the next cast (benchmark only)
		CombatService.DevCast(player, CFG.AutoCastSkill)
	end
end

-- Waits `seconds`, calling `tickFn(now)` about 10× per second. False if the run was cancelled.
local function waitFor(seconds: number, myToken: number, tickFn: ((number) -> ())?): boolean
	local deadline = os.clock() + seconds
	while os.clock() < deadline do
		task.wait(0.1)
		if token ~= myToken then
			return false
		end
		if tickFn then
			tickFn(os.clock())
		end
	end
	return token == myToken
end

local function fmt(summary: PerfMath.Summary): string
	return string.format(
		"mean %.3f | p50 %.3f | p95 %.3f | p99 %.3f | max %.3f ms (n=%d)",
		summary.mean,
		summary.p50,
		summary.p95,
		summary.p99,
		summary.max,
		summary.count
	)
end

local function field(samples: { PerfService.Sample }, key: string): { number }
	local values = {}
	for _, sample in samples do
		local v = sample[key]
		if type(v) == "number" then
			table.insert(values, v)
		end
	end
	return values
end

local function report(conditions: { [string]: any }, captured: PerfService.Capture)
	local ticks = PerfMath.summarize(captured.ticks)
	local seconds = captured.seconds
	local enemies = PerfMath.summarize(field(seconds, "enemies"))
	local rate = PerfMath.summarize(field(seconds, "ticksPerSecond"))
	local query = PerfMath.summarize(field(seconds, "queryMs"))
	local projectile = PerfMath.summarize(field(seconds, "projectileMs"))
	local projectileMax = PerfMath.summarize(field(seconds, "projectileMsMax"))
	local snapshot = PerfMath.summarize(field(seconds, "snapshotKBps"))
	local events = PerfMath.summarize(field(seconds, "eventMessagesPerSecond"))
	local damage = PerfMath.summarize(field(seconds, "damageEntriesPerSecond"))
	local projectiles = PerfMath.summarize(field(seconds, "projectiles"))
	local first, last = seconds[1] or {}, seconds[#seconds] or {}
	local function delta(key: string, unit: string): string
		local a, b = first[key], last[key]
		if type(a) ~= "number" or type(b) ~= "number" then
			return "n/a"
		end
		return string.format("%.1f → %.1f %s", a, b, unit)
	end
	local lines = {
		"===== ARMAGEDDON BENCHMARK – SERVER =====",
		string.format(
			"Scenario %s | %s | warm-up %d s | seed %d | monster level %d | players %d",
			conditions.scenario,
			conditions.settings,
			CFG.WarmupSeconds,
			CFG.Seed,
			CFG.MonsterLevel,
			conditions.players
		),
		string.format(
			"Enemies alive during window: min %d / avg %.0f / max %d | projectiles avg %.0f / max %d",
			enemies.min,
			enemies.mean,
			enemies.max,
			projectiles.mean,
			projectiles.max
		),
		"[MEASURED] Enemy simulation per tick: " .. fmt(ticks),
		string.format(
			"[MEASURED] Tick rate: avg %.1f / min %.1f per s (target %d)",
			rate.mean,
			rate.min,
			conditions.tickRate
		),
		string.format("[MEASURED] Neighbour queries + separation: avg %.3f ms per tick", query.mean),
		string.format(
			"[MEASURED] Projectile step: avg %.3f ms per frame, worst frame %.3f ms",
			projectile.mean,
			projectileMax.max
		),
		string.format(
			"[MEASURED] Snapshot payload %.2f KB/s (payload bytes only; Roblox packet overhead not included)",
			snapshot.mean
		),
		string.format(
			"[MEASURED] EnemyEvents %.1f messages/s | DamageDealt %.1f entries/s, dropped (cumulative) %s",
			events.mean,
			damage.mean,
			tostring(last.damageDropped)
		),
		string.format(
			"[ENGINE] Memory %s | Lua heap %s | Instances %s | DataSend %s",
			delta("memoryMb", "MB"),
			delta("luaHeapKb", "KB"),
			delta("instances", ""),
			delta("dataSendKbps", "kbps")
		),
		string.format(
			"Goal check (preliminary engineering goal, Studio only): enemy tick mean < 5 ms → %s (p95 %.2f ms)",
			if ticks.count == 0 then "NO DATA" elseif ticks.mean < 5 then "MET" else "NOT MET",
			ticks.p95
		),
		"Studio timings depend on the machine and include Studio overhead; record them with the hardware used.",
		"==========================================",
	}
	print(table.concat(lines, "\n"))
end

local function runScenario(player: Player, scenario: string)
	if running then
		print("[Benchmark] A benchmark is already running (use Bench: Stop)")
		return
	end
	running = true
	token += 1
	local myToken = token
	local presetId = if scenario == "Boss Summons" then "FoJBase" else settings.combat
	local conditions = {
		scenario = scenario,
		settings = if scenario == "Boss Summons"
			then string.format(
				"Gatekeeper + forced summons every %d s | Window %d s",
				CFG.SummonInterval,
				settings.window
			)
			else describeSettings(),
		type = settings.type,
		count = if scenario == "Boss Summons" then 1 else settings.count,
		combat = presetId,
		window = settings.window,
		warmup = CFG.WarmupSeconds,
		seed = CFG.Seed,
		players = #game:GetService("Players"):GetPlayers(),
		tickRate = PerfService.GetLatest().tickRateTarget or 20,
	}
	print("[Benchmark] Starting: " .. conditions.scenario .. " – " .. conditions.settings)

	task.spawn(function()
		prepare(player, presetId)
		local entries = if scenario == "Boss Summons" then {} else plan(settings.count, settings.type)
		local alive: { [number]: number? } = {}
		if scenario == "Boss Summons" then
			BossService.Spawn(CFG.BossId, { xpEligible = false })
		else
			refill(entries, alive)
		end

		local nextRefill, nextCast, nextSummon = 0, 0, 0
		local function step(now: number)
			if scenario == "Boss Summons" then
				if not BossService.IsActive() then
					BossService.Spawn(CFG.BossId, { xpEligible = false })
				end
				if now >= nextSummon then
					nextSummon = now + CFG.SummonInterval
					BossService.ForceSummon()
				end
			elseif now >= nextRefill then
				nextRefill = now + CFG.RefillInterval
				refill(entries, alive)
			end
			if presetId ~= "None" and scenario ~= "Boss Summons" and now >= nextCast then
				nextCast = now + CFG.AutoCastInterval
				autoCast(player)
			end
		end

		PerfService.SetExtra("Bench", { state = "WarmingUp", conditions = conditions })
		if not waitFor(CFG.WarmupSeconds, myToken, step) then
			PerfService.SetExtra("Bench", { state = "Cancelled", conditions = conditions })
			return cleanup(player)
		end
		PerfService.BeginCapture()
		PerfService.SetExtra("Bench", { state = "Measuring", conditions = conditions, startedAt = os.clock() })
		local completed = waitFor(settings.window, myToken, step)
		local captured = PerfService.EndCapture()
		if not completed or not captured then
			PerfService.SetExtra("Bench", { state = "Cancelled", conditions = conditions })
			return cleanup(player)
		end
		PerfService.SetExtra("Bench", { state = "Done", conditions = conditions })
		report(conditions, captured)
		cleanup(player)
	end)
end

-- Lifecycle test --------------------------------------------------------------------------------

local LIFECYCLE_KEYS = {
	"enemies",
	"projectiles",
	"targets",
	"beamsPending",
	"summonsPending",
	"luaHeapKb",
	"memoryMb",
	"instances",
}

local function runLifecycle(player: Player)
	if running then
		print("[Benchmark] A benchmark is already running (use Bench: Stop)")
		return
	end
	running = true
	token += 1
	local myToken = token
	local L = CFG.Lifecycle
	print(
		string.format(
			"[Lifecycle] Starting %d cleanup cycles (≈ %d s)",
			L.Cycles,
			L.Cycles * (L.CombatSeconds + L.BossSeconds + L.SettleSeconds + 1)
		)
	)

	task.spawn(function()
		prepare(player, "FoJTargets5")
		local samples: { PerfService.Sample } = {}
		for cycle = 1, L.Cycles do
			PerfService.SetExtra("Lifecycle", { state = "Running", cycle = cycle, total = L.Cycles })
			-- 1–2. enemy group + combat effects
			local entries = plan(L.GroupSize, "Mixed")
			refill(entries, {})
			local nextCast = 0
			if
				not waitFor(L.CombatSeconds, myToken, function(now)
					if now >= nextCast then
						nextCast = now + CFG.AutoCastInterval
						autoCast(player)
					end
				end)
			then
				break
			end
			-- 3–4. boss, phase II and III (summons) while combat continues
			BossService.Spawn(CFG.BossId, { xpEligible = false })
			local phase = 0
			local bossStarted = os.clock()
			if
				not waitFor(L.BossSeconds, myToken, function(now)
					local elapsed = now - bossStarted
					if phase == 0 and elapsed > 2 then
						phase = 1
						BossService.SetHealthFraction(0.69)
					elseif phase == 1 and elapsed > L.BossSeconds / 2 then
						phase = 2
						BossService.SetHealthFraction(0.29)
					end
					if now >= nextCast then
						nextCast = now + CFG.AutoCastInterval
						autoCast(player)
					end
				end)
			then
				break
			end
			-- 5. reset, settle, sample
			clearEncounter()
			if not waitFor(L.SettleSeconds, myToken, nil) then
				break
			end
			local sample = PerfService.Sample()
			table.insert(samples, sample)
			PerfService.SetExtra("Lifecycle", { state = "Sampled", cycle = cycle, total = L.Cycles })
			print(
				string.format(
					"[Lifecycle] cycle %d/%d: enemies %d, projectiles %d, targets %d, beams %d, summons %d, Lua heap %.0f KB, memory %.1f MB, instances %s",
					cycle,
					L.Cycles,
					sample.enemies,
					sample.projectiles,
					sample.targets,
					sample.beamsPending,
					sample.summonsPending,
					sample.luaHeapKb or 0,
					sample.memoryMb or 0,
					tostring(sample.instances)
				)
			)
		end

		if token == myToken and #samples > 0 then
			local lines = { "===== ARMAGEDDON LIFECYCLE TEST – SERVER =====" }
			for _, key in LIFECYCLE_KEYS do
				local values = field(samples, key)
				local verdict = PerfMath.growthVerdict(values, L.WarmupCycles, L.RelTolerance, L.AbsTolerance)
				local parts = {}
				for _, v in values do
					table.insert(parts, string.format("%.0f", v))
				end
				table.insert(lines, string.format("%-15s %-13s %s", key, verdict, table.concat(parts, " → ")))
			end
			table.insert(
				lines,
				"enemies, projectiles, beamsPending and summonsPending must be 0 after every reset; targets = player characters + training dummies (constant). 'Growing' on memory/instances after the warm-up cycle needs a longer run to confirm (GC timing varies)."
			)
			print(table.concat(lines, "\n"))
			PerfService.SetExtra("Lifecycle", { state = "Done", cycle = #samples, total = L.Cycles })
		else
			PerfService.SetExtra("Lifecycle", { state = "Cancelled", cycle = #samples, total = L.Cycles })
		end
		cleanup(player)
	end)
end

-- P2.1: dashboard dropdowns send the chosen value (validated against the option list by
-- DevCommands.check before the handler runs).
local function setSetting(key: string, list: { any }, value: any)
	if table.find(list, value) == nil then
		return
	end
	local values = settings :: any
	values[key] = value
	publishSettings()
end

function BenchmarkService.Init()
	-- Handlers are registered everywhere (DevService checks every listed command has one), but
	-- they are reachable only through the DevCommand remote, which exists only in Studio.
	DevService.RegisterHandler("BenchType", function(_player, value)
		setSetting("type", CFG.Types, value)
	end)
	DevService.RegisterHandler("BenchCount", function(_player, value)
		setSetting("count", CFG.Counts, value)
	end)
	DevService.RegisterHandler("BenchCombat", function(_player, value)
		setSetting("combat", CFG.Combat, value)
	end)
	DevService.RegisterHandler("BenchWindow", function(_player, value)
		setSetting("window", CFG.Windows, value)
	end)
	DevService.RegisterHandler("BenchStart", function(player)
		runScenario(player, "Enemies")
	end)
	DevService.RegisterHandler("BenchSummons", function(player)
		runScenario(player, "Boss Summons")
	end)
	DevService.RegisterHandler("BenchLifecycle", function(player)
		runLifecycle(player)
	end)
	DevService.RegisterHandler("BenchStop", function()
		if running then
			token += 1 -- the running task notices within 0.1 s and cleans up
			print("[Benchmark] Stopping…")
		else
			print("[Benchmark] Nothing running")
		end
	end)
end

function BenchmarkService.Start()
	if not RunService:IsStudio() then
		return
	end
	publishSettings()
end

return BenchmarkService
