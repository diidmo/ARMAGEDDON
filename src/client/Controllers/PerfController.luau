--!strict
--[[
	PerfController – STUDIO ONLY performance panel, report export and benchmark frame capture
	(M10). Never built outside Studio.

	Dev panel → "Performance Panel (open/close)": live numbers, refreshed every PanelRefresh s.
	Dev panel → "Performance Report → Output": the same numbers as copyable text in Output.

	Labels:  MEASURED = timed or counted by our code · ENGINE = Roblox Stats / Lua heap values
	         (in Play Solo the client and server share one process) · SERVER = published by the
	         server's PerfService once per second.
	Frame times come from RenderStepped deltas kept in a fixed ring (no allocation per frame).
	FPS "average" = frames / time over the ring; p95/p99 are frame-time percentiles (higher =
	worse stutter); "1% low FPS" = 1000 / p99 frame time.

	Benchmarks: when the server's BenchmarkService enters "Measuring" this controller records
	every frame time until "Done" and prints the client half of the report (same conditions).
	Lifecycle test: client counters are sampled after each cycle and judged at the end.
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Stats = game:GetService("Stats")

local BenchmarkConfig = require(ReplicatedStorage.Shared.Config.Benchmark)
local HUDConfig = require(ReplicatedStorage.Shared.Config.HUD)
local PerfMath = require(ReplicatedStorage.Shared.Util.PerfMath)
local AudioController = require(script.Parent.AudioController)
local DevPanelController = require(script.Parent.DevPanelController)
local EffectsController = require(script.Parent.EffectsController)
local EnemyController = require(script.Parent.EnemyController)
local SettingsController = require(script.Parent.SettingsController)
local VfxController = require(script.Parent.VfxController)

local GUI_NAME = "ArmageddonPerfPanel"
local CFG = BenchmarkConfig

local PerfController = {}

local frames = PerfMath.newRing(CFG.FrameSamples)
local benchFrames: { number }? = nil
local benchConditions: { [string]: any }? = nil
local lifecycleSamples: { { [string]: number } } = {}
local gui: ScreenGui? = nil
local textLabel: TextLabel? = nil
local lastRefresh = 0

local function engine(read: () -> number): number?
	local ok, value = pcall(read)
	return if ok and type(value) == "number" then value else nil
end

local function num(value: any, format: string): string
	return if type(value) == "number" then string.format(format, value) else "n/a"
end

local function decode(name: string): any
	local folder = ReplicatedStorage:FindFirstChild("DevPerf")
	local raw = folder and folder:GetAttribute(name)
	if type(raw) ~= "string" then
		return nil
	end
	local ok, value = pcall(HttpService.JSONDecode, HttpService, raw)
	return if ok then value else nil
end

-- Client counters (cheap: a few table lengths and one GetChildren).
local function clientCounts(): { [string]: number }
	local counts: { [string]: number } = {}
	for _, source in
		{
			EnemyController.GetStats(),
			EffectsController.GetStats(),
			VfxController.GetStats(),
			AudioController.GetStats(),
		}
	do
		for key, value in source do
			counts[key] = value
		end
	end
	counts.luaHeapKb = engine(function()
		return collectgarbage("count")
	end) or 0
	counts.memoryMb = engine(function()
		return Stats:GetTotalMemoryUsageMb()
	end) or 0
	counts.instances = engine(function()
		return (Stats :: any).InstanceCount
	end) or 0
	return counts
end

local function frameLine(times: { number }): (string, PerfMath.Summary, number)
	local ms = table.create(#times)
	for index, dt in times do
		ms[index] = dt * 1000
	end
	local summary = PerfMath.summarize(ms)
	local fps = PerfMath.averageFps(times)
	local line = string.format(
		"avg FPS %.1f | frame ms p50 %.2f / p95 %.2f / p99 %.2f / max %.2f | 1%% low FPS %.0f (n=%d)",
		fps,
		summary.p50,
		summary.p95,
		summary.p99,
		summary.max,
		if summary.p99 > 0 then 1000 / summary.p99 else 0,
		summary.count
	)
	return line, summary, fps
end

local function buildLines(): { string }
	local lines = {}
	local counts = clientCounts()
	local recent = PerfMath.values(frames)
	local frameText = frameLine(recent)
	local lastDt = recent[((frames.nextIndex - 2) % frames.capacity) + 1]
	table.insert(lines, "CLIENT")
	table.insert(
		lines,
		string.format(
			"[MEASURED] FPS now %s | last %d frames: %s",
			num(lastDt and 1 / lastDt, "%.0f"),
			#recent,
			frameText
		)
	)
	table.insert(
		lines,
		string.format(
			"[MEASURED] Enemies rendered %d | models pooled %d | dying %d | telegraphs %d (pooled %d)",
			counts.enemies,
			counts.modelsPooled,
			counts.dying,
			counts.telegraphs,
			counts.telegraphsPooled
		)
	)
	table.insert(
		lines,
		string.format(
			"[MEASURED] Projectile visuals %d | damage numbers %d (pooled %d) | effect parts %d | lights %d/%d | particle anchors %d",
			counts.projectileVisuals,
			counts.damageNumbers,
			counts.damageNumbersPooled,
			counts.effectInstances,
			counts.lightsBusy,
			counts.lightsPooled,
			counts.emitterAnchors
		)
	)
	table.insert(
		lines,
		string.format(
			"[MEASURED] Audio voices %d/%d (previews %d) | quality %s",
			counts.voicesBusy,
			counts.voicePool,
			counts.previews,
			SettingsController.GetQuality()
		)
	)
	table.insert(
		lines,
		string.format(
			"[ENGINE] Memory %s MB | Lua heap %s KB | instances %s | receive %s kbps",
			num(counts.memoryMb, "%.1f"),
			num(counts.luaHeapKb, "%.0f"),
			num(counts.instances, "%d"),
			num(
				engine(function()
					return (Stats :: any).DataReceiveKbps
				end),
				"%.1f"
			)
		)
	)

	local server = decode("Server")
	table.insert(lines, "SERVER (published once per second)")
	if type(server) == "table" then
		local tags = {}
		for tag, count in server.byTag or {} do
			table.insert(tags, string.format("%s %d", tag, count))
		end
		table.insert(
			lines,
			string.format(
				"[MEASURED] Enemies %s/%s (%s) | projectiles %s/%s (enemy %s/%s) | targets %s | beams pending %s | summons pending %s | players %s",
				num(server.enemies, "%d"),
				num(server.enemyCap, "%d"),
				if #tags > 0 then table.concat(tags, ", ") else "none",
				num(server.projectiles, "%d"),
				num(server.projectileCap, "%d"),
				num(server.projectilesEnemy, "%d"),
				num(server.enemyProjectileCap, "%d"),
				num(server.targets, "%d"),
				num(server.beamsPending, "%d"),
				num(server.summonsPending, "%d"),
				num(server.players, "%d")
			)
		)
		table.insert(
			lines,
			string.format(
				"[MEASURED] Enemy sim %s ms/tick (p95 %s, p99 %s, max %s) | tick rate %s/%s per s | queries %s ms/tick | projectiles %s ms/frame (max %s)",
				num(server.simMs, "%.3f"),
				num(server.simP95, "%.3f"),
				num(server.simP99, "%.3f"),
				num(server.simMsMax, "%.3f"),
				num(server.ticksPerSecond, "%.1f"),
				num(server.tickRateTarget, "%d"),
				num(server.queryMs, "%.3f"),
				num(server.projectileMs, "%.3f"),
				num(server.projectileMsMax, "%.3f")
			)
		)
		table.insert(
			lines,
			string.format(
				"[MEASURED] Snapshots %s KB/s payload (%s pkt/s) | EnemyEvents %s msg/s in %s batches/s | projectile events %s/s | damage numbers %s/s (dropped %s, waiting %s)",
				num(server.snapshotKBps, "%.2f"),
				num(server.snapshotPacketsPerSecond, "%.0f"),
				num(server.eventMessagesPerSecond, "%.0f"),
				num(server.eventBatchesPerSecond, "%.0f"),
				num(server.projectileEventsPerSecond, "%.0f"),
				num(server.damageEntriesPerSecond, "%.0f"),
				num(server.damageDropped, "%d"),
				num(server.damageWaiting, "%d")
			)
		)
		table.insert(
			lines,
			string.format(
				"[ENGINE] Server memory %s MB | Lua heap %s KB | instances %s | send %s kbps | heartbeat %s ms",
				num(server.memoryMb, "%.1f"),
				num(server.luaHeapKb, "%.0f"),
				num(server.instances, "%d"),
				num(server.dataSendKbps, "%.1f"),
				num(server.heartbeatMs, "%.2f")
			)
		)
	else
		table.insert(lines, "(no server data yet)")
	end

	local settings = decode("BenchSettings")
	local bench = decode("Bench")
	local lifecycle = decode("Lifecycle")
	table.insert(lines, "BENCHMARK")
	if type(settings) == "table" then
		table.insert(
			lines,
			string.format(
				"Next run: Type %s | Count %s | Combat %s | Window %s s",
				tostring(settings.type),
				tostring(settings.count),
				tostring(settings.combat),
				tostring(settings.window)
			)
		)
	end
	if type(bench) == "table" then
		table.insert(lines, "Last state: " .. tostring(bench.state))
	end
	if type(lifecycle) == "table" then
		table.insert(
			lines,
			string.format(
				"Lifecycle: %s (cycle %s/%s)",
				tostring(lifecycle.state),
				tostring(lifecycle.cycle),
				tostring(lifecycle.total)
			)
		)
	end
	return lines
end

local function refreshPanel()
	local label = textLabel
	if label then
		label.Text = table.concat(buildLines(), "\n")
	end
end

local function build(): ScreenGui
	local screen = Instance.new("ScreenGui")
	screen.Name = GUI_NAME
	screen.ResetOnSpawn = false
	screen.DisplayOrder = 25
	screen.Enabled = false

	local frame = Instance.new("Frame")
	frame.AnchorPoint = Vector2.new(1, 0)
	frame.Position = UDim2.new(1, -12, 0, 64)
	frame.Size = UDim2.fromOffset(620, 0)
	frame.AutomaticSize = Enum.AutomaticSize.Y
	frame.BackgroundColor3 = HUDConfig.Colors.PanelDark
	frame.BackgroundTransparency = 0.1
	frame.BorderSizePixel = 0
	frame.Parent = screen
	local stroke = Instance.new("UIStroke")
	stroke.Color = HUDConfig.Colors.GoldDim
	stroke.Parent = frame
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, 6)
	padding.PaddingBottom = UDim.new(0, 6)
	padding.PaddingLeft = UDim.new(0, 8)
	padding.PaddingRight = UDim.new(0, 8)
	padding.Parent = frame

	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.new(1, 0, 0, 0)
	label.AutomaticSize = Enum.AutomaticSize.Y
	label.Font = Enum.Font.Code
	label.TextSize = 12
	label.TextColor3 = HUDConfig.Colors.Text
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Top
	label.TextWrapped = true
	label.Text = "…"
	label.Parent = frame
	textLabel = label
	return screen
end

local function togglePanel()
	if not gui then
		local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
		local old = playerGui:FindFirstChild(GUI_NAME)
		if old then
			old:Destroy()
		end
		gui = build()
		gui.Parent = playerGui
	end
	local screen = gui :: ScreenGui
	screen.Enabled = not screen.Enabled
	refreshPanel()
end

local function printReport()
	local lines = buildLines()
	table.insert(
		lines,
		1,
		string.format(
			"===== ARMAGEDDON PERFORMANCE REPORT (Studio, %s, quality %s) =====",
			DateTime.now():FormatLocalTime("YYYY-MM-DD HH:mm:ss", "en-us"),
			SettingsController.GetQuality()
		)
	)
	table.insert(lines, "MEASURED = timed/counted by game code; ENGINE = Roblox Stats (Play Solo shares one process).")
	table.insert(lines, "===============================================================")
	print(table.concat(lines, "\n"))
end

-- Benchmark state changes (published by the server's BenchmarkService).
local function onBenchChanged()
	local bench = decode("Bench")
	if type(bench) ~= "table" then
		return
	end
	if bench.state == "Measuring" then
		benchFrames = {}
		benchConditions = bench.conditions
	elseif bench.state == "Done" and benchFrames then
		local captured = benchFrames :: { number }
		benchFrames = nil
		local conditions = benchConditions or bench.conditions or {}
		local line = frameLine(captured)
		local counts = clientCounts()
		print(table.concat({
			"===== ARMAGEDDON BENCHMARK – CLIENT (" .. Players.LocalPlayer.Name .. ") =====",
			string.format(
				"Scenario %s | %s | quality %s | warm-up %s s",
				tostring(conditions.scenario),
				tostring(conditions.settings),
				SettingsController.GetQuality(),
				tostring(conditions.warmup)
			),
			"[MEASURED] " .. line,
			string.format(
				"[MEASURED] At end: enemies rendered %d, models pooled %d, damage numbers %d, effect parts %d, voices %d/%d",
				counts.enemies,
				counts.modelsPooled,
				counts.damageNumbers,
				counts.effectInstances,
				counts.voicesBusy,
				counts.voicePool
			),
			string.format(
				"[ENGINE] Memory %.1f MB | Lua heap %.0f KB | instances %d",
				counts.memoryMb,
				counts.luaHeapKb,
				counts.instances
			),
			"Goal reference (preliminary): 60 FPS = 16.7 ms frames. Studio numbers depend on the machine and Studio overhead.",
			"==========================================",
		}, "\n"))
	elseif bench.state == "Cancelled" then
		benchFrames = nil
	end
end

local LIFECYCLE_KEYS = {
	"enemies",
	"modelsPooled",
	"dying",
	"telegraphs",
	"projectileVisuals",
	"damageNumbers",
	"effectInstances",
	"lightsBusy",
	"voicesBusy",
	"luaHeapKb",
	"memoryMb",
	"instances",
}

local function onLifecycleChanged()
	local lifecycle = decode("Lifecycle")
	if type(lifecycle) ~= "table" then
		return
	end
	if lifecycle.state == "Running" and lifecycle.cycle == 1 then
		table.clear(lifecycleSamples)
	elseif lifecycle.state == "Sampled" then
		table.insert(lifecycleSamples, clientCounts())
	elseif lifecycle.state == "Done" then
		local L = CFG.Lifecycle
		local lines = { "===== ARMAGEDDON LIFECYCLE TEST – CLIENT =====" }
		for _, key in LIFECYCLE_KEYS do
			local values = {}
			for _, sample in lifecycleSamples do
				table.insert(values, sample[key] or 0)
			end
			local parts = {}
			for _, v in values do
				table.insert(parts, string.format("%.0f", v))
			end
			table.insert(
				lines,
				string.format(
					"%-18s %-13s %s",
					key,
					PerfMath.growthVerdict(values, L.WarmupCycles, L.RelTolerance, L.AbsTolerance),
					table.concat(parts, " → ")
				)
			)
		end
		table.insert(
			lines,
			"Active counts (enemies, dying, telegraphs, projectiles, numbers, lights, voices) should be 0 after each reset; pooled counts may stay > 0 (reused)."
		)
		print(table.concat(lines, "\n"))
	end
end

function PerfController.Init()
	if not RunService:IsStudio() then
		return -- never available in a published game
	end
	DevPanelController.SetClientHandler("PerfPanel", togglePanel)
	DevPanelController.SetClientHandler("PerfReport", printReport)
end

function PerfController.Start()
	if not RunService:IsStudio() then
		return
	end
	RunService.RenderStepped:Connect(function(dt)
		PerfMath.push(frames, dt)
		local capture = benchFrames
		if capture and #capture < CFG.MaxBenchFrames then
			table.insert(capture, dt)
		end
		local screen = gui
		if screen and screen.Enabled then
			local now = os.clock()
			if now - lastRefresh >= CFG.PanelRefresh then
				lastRefresh = now
				refreshPanel()
			end
		end
	end)
	task.spawn(function()
		local folder = ReplicatedStorage:WaitForChild("DevPerf", 30)
		if not folder then
			return
		end
		folder:GetAttributeChangedSignal("Bench"):Connect(onBenchChanged)
		folder:GetAttributeChangedSignal("Lifecycle"):Connect(onLifecycleChanged)
	end)
end

return PerfController
