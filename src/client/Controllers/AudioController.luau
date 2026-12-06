--!strict
--[[
	AudioController – client audio (M9, revised in M9.1). Cosmetic only; the server sends no audio.

	- Categories: one SoundGroup per Config/Audio category (Combat, Environment, UI, Music).
	  Group volume = Master% × Category% (the player's settings). Each sound adds its own base
	  volume and the current ducking multiplier:
	      effective = Master × Category × base × duck          (Util/AudioMath.effectiveVolume)
	- Listener (M9.1): the isometric camera sits 70+ studs from the character, so with the
	  default camera listener every positional sound was attenuated to ~10–15 %. The listener is
	  now placed at the local character (oriented like the camera, so left/right still match
	  the screen); positional sounds use per-purpose RollOff profiles (Skill / Enemy / Boss).
	- One-shots: Play(key, position?) uses a fixed pool of Config/Audio.PoolSize Sounds – no
	  Sound is created per play. A slot stays busy while its sound is actually playing (Ended /
	  IsPlaying), at most MaxOneShotSeconds. Slot choice is priority based
	  (Util/AudioMath.chooseSlot): Low sounds may use at most PriorityMaxSlots.Low slots, and
	  when the pool is full a higher-priority sound interrupts a LOWER-priority one (lowest first, then oldest) –
	  repeated demon sounds can never block Victory, BossDeath or a boss warning.
	  Per-sound throttles (maxConcurrent / minInterval) still apply (AoE hits).
	- Ducking (M9.1): Config/Audio.Ducking rules (Victory, BossDeath, PlayerDeath, BossIntro,
	  PhaseTransition) temporarily lower music, ambience and Low one-shots and restore them
	  smoothly; overlapping requests use the lowest multiplier; cleared on encounter reset.
	  The player's volume settings are never modified.
	- Victory after BossDeath: the Victory sting starts at least VictoryAfterBossDeath seconds
	  after the BossDeath sound (client-side only; the server's victory is not delayed). A sting
	  still waiting when the encounter resets is cancelled ("EncounterCleanup").
	- Loops: lava / portal ambience (2D) and normal / boss music with a crossfade on
	  EncounterState.State. Victory only happens in a real encounter (Start Boss Encounter or
	  wave 10) – a dev-spawned boss has no Victory state.
	- Diagnostics (Studio tools): every request is recorded in a bounded log (AudioMath.newLog)
	  with its source script, start / rejection reason, effective volume, interrupted /
	  completed. Debug mode prints events live (rate-limited); counters and recent events can be
	  printed on demand. Mixer support: session-local base-volume overrides, isolated previews
	  (one preview Sound per asset at most), mute music / ambience, solo.
]]

local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local AudioConfig = require(ReplicatedStorage.Shared.Config.Audio)
local AudioMath = require(ReplicatedStorage.Shared.Util.AudioMath)
local PlayerAttributes = require(ReplicatedStorage.Shared.PlayerAttributes)
local DevPanelController = require(script.Parent.DevPanelController)
local SettingsController = require(script.Parent.SettingsController)

local REASONS = AudioMath.Reasons
local DEBUG_LINES_PER_SECOND = 15

type PoolSlot = {
	sound: Sound,
	attachment: Attachment,
	busy: boolean,
	rank: number,
	key: string,
	startedAt: number,
	entry: AudioMath.LogEntry?,
	baseVolume: number,
	low: boolean,
}

type Pending = { key: string, at: number, token: number, source: string }

local AudioController = {}

local groups: { [string]: SoundGroup } = {}
local pool: { PoolSlot } = {}
local limiter = AudioMath.newLimiter()
local ducker = AudioMath.newDucker()
local log = AudioMath.newLog(AudioConfig.DiagnosticsCapacity)
local rng = Random.new()
local music: { [string]: Sound } = {}
local ambient: { [string]: Sound } = {}
local loadStatus: { [string]: boolean } = {} -- asset id -> loaded (nil = not checked yet)
local baseVolumes: { [string]: number } = {} -- session-local mix (keys and "Music.X"/"Ambient.X")
local previews: { [string]: Sound } = {}
local currentMusic = ""
local fadeFrom, fadeTo = "", ""
local fadeStarted = 0
local muteMusic, muteAmbience = false, false
local soloKey: string? = nil
local debugMode = false
local debugWindowStart, debugLines, debugSuppressed = 0, 0, 0
local pending: { Pending } = {}
local pendingToken = 0
local lastBossDeathAt: number? = nil

-- Mix ------------------------------------------------------------------------------------------

local function loopEntry(path: string): AudioConfig.LoopEntry?
	local group, name = string.match(path, "^(%a+)%.(%a+)$")
	if group == "Music" then
		return AudioConfig.Music[name or ""]
	elseif group == "Ambient" then
		return AudioConfig.Ambient[name or ""]
	end
	return nil
end

-- id / category / default base volume of a one-shot key or a "Music.X" / "Ambient.X" loop.
local function describe(key: string): (string, string, number)
	local entry = AudioConfig.Sounds[key]
	if entry then
		return entry.id, entry.category, entry.volume
	end
	local loop = loopEntry(key)
	if loop then
		return loop.id, loop.category, loop.volume
	end
	return "", "Combat", 0
end

local function resetMix()
	for key, entry in AudioConfig.Sounds do
		baseVolumes[key] = entry.volume
	end
	for name, entry in AudioConfig.Music do
		baseVolumes["Music." .. name] = entry.volume
	end
	for name, entry in AudioConfig.Ambient do
		baseVolumes["Ambient." .. name] = entry.volume
	end
end
resetMix()

local function categoryVolume(category: string): (number, number)
	return SettingsController.GetVolume("Master"), SettingsController.GetVolume(category)
end

local function applyGroupVolumes()
	local master = SettingsController.GetVolume("Master")
	for _, category in AudioConfig.Categories do
		local group = groups[category]
		if group then
			group.Volume = AudioMath.effectiveVolume(master, SettingsController.GetVolume(category), 1)
		end
	end
end

-- Effective 0..1 volume of `key` right now (settings × base × current ducking).
function AudioController.EffectiveVolume(key: string): number
	local _, category, default = describe(key)
	local master, categoryPercent = categoryVolume(category)
	local duck = 1
	local now = os.clock()
	if string.sub(key, 1, 6) == "Music." then
		duck = AudioMath.duckMultiplier(ducker, "music", now)
	elseif string.sub(key, 1, 8) == "Ambient." then
		duck = AudioMath.duckMultiplier(ducker, "ambient", now)
	else
		local entry = AudioConfig.Sounds[key]
		if entry and entry.priority == "Low" then
			duck = AudioMath.duckMultiplier(ducker, "low", now)
		end
	end
	return AudioMath.effectiveVolume(master, categoryPercent, baseVolumes[key] or default, duck)
end

-- Diagnostics ----------------------------------------------------------------------------------

local function callerSource(): string
	local source, line = debug.info(3, "sl")
	local name = if type(source) == "string" then (string.match(source, "([%w_]+)$") or source) else "?"
	return string.format("%s:%s", name, tostring(line or "?"))
end

local function debugPrint(text: string)
	if not debugMode then
		return
	end
	local now = os.clock()
	if now - debugWindowStart >= 1 then
		if debugSuppressed > 0 then
			print(string.format("[AudioDebug] … %d more events (rate-limited)", debugSuppressed))
		end
		debugWindowStart, debugLines, debugSuppressed = now, 0, 0
	end
	if debugLines < DEBUG_LINES_PER_SECOND then
		debugLines += 1
		print("[AudioDebug] " .. text)
	else
		debugSuppressed += 1
	end
end

local function record(
	key: string,
	source: string,
	started: boolean,
	reason: string?,
	volume: number
): AudioMath.LogEntry
	local entry = AudioMath.logRequest(log, os.clock(), key, source, started, reason, volume)
	debugPrint(
		string.format(
			"%s from %s: %s (vol %.2f)",
			key,
			source,
			if started then "started" else "rejected – " .. tostring(entry.reason),
			volume
		)
	)
	return entry
end

local function finishSlot(slot: PoolSlot, interrupted: boolean)
	if not slot.busy then
		return
	end
	slot.busy = false
	local entry = slot.entry
	if entry then
		AudioMath.finishEntry(log, entry, interrupted)
		if interrupted then
			debugPrint(slot.key .. " interrupted")
		end
	end
	slot.entry = nil
end

-- Playback -------------------------------------------------------------------------------------

local function isFinite(v: Vector3): boolean
	return v.X == v.X
		and v.Y == v.Y
		and v.Z == v.Z
		and math.abs(v.X) < 1e6
		and math.abs(v.Y) < 1e6
		and math.abs(v.Z) < 1e6
end

local function startDuck(key: string, length: number?)
	local rule = AudioConfig.Ducking[key]
	if not rule then
		return
	end
	local hold = math.min(rule.hold, if length and length > 0 then length else rule.hold)
	AudioMath.addDuck(
		ducker,
		{ music = rule.music, ambient = rule.ambient, low = rule.low },
		os.clock(),
		hold,
		rule.fadeIn,
		rule.restore
	)
end

local function playNow(key: string, position: Vector3?, source: string): boolean
	local entry = AudioConfig.Sounds[key]
	if not entry then
		record(key, source, false, REASONS.UnknownSound, 0)
		return false
	end
	if entry.id == "" then
		record(key, source, false, REASONS.MissingAsset, 0)
		return false
	end
	if loadStatus[entry.id] == false then
		record(key, source, false, REASONS.NotLoaded, 0)
		return false
	end
	local volume = AudioController.EffectiveVolume(key)
	if volume <= 0 or (soloKey ~= nil and soloKey ~= key) then
		record(key, source, false, REASONS.Muted, 0)
		return false
	end
	if entry.positional and position and not isFinite(position) then
		record(key, source, false, REASONS.InvalidPosition, volume)
		return false
	end
	local now = os.clock()
	local rank = AudioMath.priorityRank(entry.priority)
	local slots = table.create(#pool)
	for index, slot in pool do
		slots[index] = { busy = slot.busy, rank = slot.rank, startedAt = slot.startedAt }
	end
	local index, evicts = AudioMath.chooseSlot(slots, rank, AudioConfig.PriorityMaxSlots[entry.priority])
	if not index then
		record(key, source, false, REASONS.PoolUnavailable, volume)
		return false
	end
	local ok, reason = AudioMath.tryPlay(limiter, key, now, entry.duration, entry.maxConcurrent, entry.minInterval)
	if not ok then
		record(key, source, false, reason, volume)
		return false
	end
	local slot = pool[index]
	if evicts then
		finishSlot(slot, true)
	end
	local sound = slot.sound
	sound:Stop()
	sound.SoundId = entry.id
	sound.Looped = false
	sound.PlaybackSpeed = 1 + (rng:NextNumber() * 2 - 1) * entry.pitchVariance
	sound.SoundGroup = groups[entry.category]
	local base = baseVolumes[key] or entry.volume
	slot.baseVolume = base
	slot.low = entry.priority == "Low"
	sound.Volume = base * (if slot.low then AudioMath.duckMultiplier(ducker, "low", now) else 1)
	if entry.positional and position then
		local profile = AudioConfig.RollOff[entry.rollOff] or AudioConfig.RollOff.Enemy
		sound.RollOffMinDistance = profile.min
		sound.RollOffMaxDistance = profile.max
		slot.attachment.WorldPosition = position
		sound.Parent = slot.attachment
	else
		sound.Parent = SoundService
	end
	slot.busy = true
	slot.rank = rank
	slot.key = key
	slot.startedAt = now
	slot.entry = record(key, source, true, nil, volume)
	sound:Play()
	startDuck(key, sound.TimeLength / math.max(sound.PlaybackSpeed, 0.01))
	if key == "BossDeath" then
		lastBossDeathAt = now
	end
	return true
end

--[[
	Plays one-shot `key` (Config/Audio.Sounds). position = world position for positional
	entries (ignored otherwise). Returns true if a sound actually started.
]]
function AudioController.Play(key: string, position: Vector3?): boolean
	return playNow(key, position, callerSource())
end

-- Schedules `key` after `delay` seconds; cancelled by an encounter reset.
local function playLater(key: string, delay: number, source: string)
	if delay <= 0 then
		playNow(key, nil, source)
		return
	end
	table.insert(pending, { key = key, at = os.clock() + delay, token = pendingToken, source = source })
end

local function stepSlots(now: number)
	local lowDuck = AudioMath.duckMultiplier(ducker, "low", now)
	for _, slot in pool do
		if slot.busy then
			local sound = slot.sound
			local age = now - slot.startedAt
			if age >= AudioConfig.MaxOneShotSeconds then
				sound:Stop()
				finishSlot(slot, false)
			elseif age > 0.3 and not sound.IsPlaying then
				finishSlot(slot, false) -- finished (or never started: counted as completed)
			elseif slot.low then
				sound.Volume = slot.baseVolume * lowDuck
			end
		end
	end
	for index = #pending, 1, -1 do
		local item = pending[index]
		if item.token ~= pendingToken then
			table.remove(pending, index)
			record(item.key, item.source, false, REASONS.EncounterCleanup, 0)
		elseif now >= item.at then
			table.remove(pending, index)
			playNow(item.key, nil, item.source)
		end
	end
end

-- Loops ----------------------------------------------------------------------------------------

local function makeLoop(name: string, entry: AudioConfig.LoopEntry): Sound?
	if entry.id == "" then
		return nil
	end
	local sound = Instance.new("Sound")
	sound.Name = name
	sound.SoundId = entry.id
	sound.Looped = true
	sound.Volume = 0
	sound.SoundGroup = groups[entry.category]
	sound.Parent = SoundService
	return sound
end

local function setMusic(name: string)
	if name == currentMusic then
		return
	end
	fadeFrom, fadeTo, fadeStarted = currentMusic, name, os.clock()
	currentMusic = name
	local incoming = music[name]
	if incoming and not incoming.IsPlaying then
		incoming.Volume = 0
		incoming:Play()
	end
end

local function stepLoops(now: number)
	local out, incoming = AudioMath.crossfade(now - fadeStarted, AudioConfig.MusicCrossfade)
	local musicDuck = if muteMusic or (soloKey and string.sub(soloKey, 1, 6) ~= "Music.")
		then 0
		else AudioMath.duckMultiplier(ducker, "music", now)
	for name, sound in music do
		local weight = if name == fadeTo then incoming elseif name == fadeFrom then out else 0
		if fadeTo == "" and name == currentMusic then
			weight = 1
		end
		sound.Volume = (baseVolumes["Music." .. name] or 0) * weight * musicDuck
		if weight <= 0 and sound.IsPlaying and name ~= currentMusic then
			sound:Stop()
		end
	end
	if incoming >= 1 then
		fadeFrom, fadeTo = "", ""
	end
	local ambientDuck = if muteAmbience or (soloKey and string.sub(soloKey, 1, 8) ~= "Ambient.")
		then 0
		else AudioMath.duckMultiplier(ducker, "ambient", now)
	for name, sound in ambient do
		sound.Volume = (baseVolumes["Ambient." .. name] or 0) * ambientDuck
	end
end

-- Encounter ------------------------------------------------------------------------------------

local BOSS_STATES = { BossIntro = true, Boss = true, Victory = true }
local lastEncounterState = ""

local function encounterCleanup()
	AudioMath.clearDucking(ducker)
	pendingToken += 1 -- pending stings are dropped as "EncounterCleanup"
	lastBossDeathAt = nil
end

local function onEncounterState(state: string)
	if state == lastEncounterState then
		return
	end
	local previous = lastEncounterState
	lastEncounterState = state
	if BOSS_STATES[previous] and not BOSS_STATES[state] then
		encounterCleanup() -- reset / restart: nothing may stay ducked or queued
	end
	if state == "BossIntro" or state == "Boss" then
		setMusic("Boss")
	else
		setMusic("Normal")
	end
	if state == "Victory" then
		-- The state attribute and the boss-death message can arrive in either order: without a
		-- BossDeath sound yet, wait the full gap so the two never start together.
		local delay = if lastBossDeathAt
			then AudioMath.separationDelay(lastBossDeathAt, os.clock(), AudioConfig.VictoryAfterBossDeath)
			else AudioConfig.VictoryAfterBossDeath
		playLater("Victory", delay, "EncounterState:Victory")
	elseif state == "BossIntro" then
		playNow("BossIntro", nil, "EncounterState:BossIntro")
	end
end

local function watchPlayer()
	local player = Players.LocalPlayer
	local lastHealth = player:GetAttribute(PlayerAttributes.Health)
	player:GetAttributeChangedSignal(PlayerAttributes.Health):Connect(function()
		local health = player:GetAttribute(PlayerAttributes.Health)
		if type(health) == "number" and type(lastHealth) == "number" and health < lastHealth - 0.5 then
			if player:GetAttribute(PlayerAttributes.Alive) == true then
				playNow("PlayerDamaged", nil, "Attribute:Health")
			end
		end
		lastHealth = health
	end)
	player:GetAttributeChangedSignal(PlayerAttributes.Alive):Connect(function()
		if player:GetAttribute(PlayerAttributes.Alive) == false then
			playNow("PlayerDeath", nil, "Attribute:Alive")
		end
	end)
end

-- Listener at the local character, oriented like the camera (flat), so positional sounds are
-- measured from the player instead of the camera 70+ studs away.
local function stepListener()
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local character = Players.LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local look = camera.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 1e-3 then
		flat = Vector3.new(0, 0, -1)
	end
	local position = if root then root.Position else camera.CFrame.Position
	SoundService:SetListener(Enum.ListenerType.CFrame, CFrame.lookAt(position, position + flat.Unit))
end

-- Preload --------------------------------------------------------------------------------------

local function preloadAll(loops: { [string]: Sound })
	local probes: { Instance } = {}
	local probeByKey: { [string]: Sound } = {}
	for key, entry in AudioConfig.Sounds do
		if entry.id ~= "" then
			local probe = Instance.new("Sound")
			probe.SoundId = entry.id
			probe.Volume = 0
			probe.Parent = SoundService
			probeByKey[key] = probe
			table.insert(probes, probe)
		end
	end
	for _, sound in loops do
		table.insert(probes, sound)
	end
	local failedIds: { [string]: boolean } = {}
	local ok, err = pcall(function()
		ContentProvider:PreloadAsync(probes, function(contentId: string, status: Enum.AssetFetchStatus)
			if status ~= Enum.AssetFetchStatus.Success then
				failedIds[contentId] = true
			end
		end)
	end)
	if not ok then
		warn("[Audio] preload error: " .. tostring(err))
	end
	local failed: { string } = {}
	local total, loaded = 0, 0
	local function check(key: string, sound: Sound)
		total += 1
		local good = not failedIds[sound.SoundId] and sound.IsLoaded
		loadStatus[sound.SoundId] = good
		if good then
			loaded += 1
		else
			table.insert(failed, key)
		end
	end
	for key, probe in probeByKey do
		check(key, probe)
		probe:Destroy()
	end
	for name, sound in loops do
		check(name, sound)
	end
	table.sort(failed)
	if #failed > 0 then
		warn(string.format("[Audio] assets loaded: %d/%d – FAILED: %s", loaded, total, table.concat(failed, ", ")))
	else
		print(string.format("[Audio] assets loaded: %d/%d", loaded, total))
	end
end

-- Studio tools (mixer, diagnostics) ------------------------------------------------------------

-- All 28 keys in display order: one-shots (sorted), then music and ambience loops.
function AudioController.GetMixKeys(): { string }
	local keys = {}
	for key in AudioConfig.Sounds do
		table.insert(keys, key)
	end
	table.sort(keys)
	for _, name in { "Music.Normal", "Music.Boss", "Ambient.Lava", "Ambient.Portals" } do
		table.insert(keys, name)
	end
	return keys
end

function AudioController.Describe(key: string): (string, string, boolean?)
	local id, category = describe(key)
	return id, category, loadStatus[id]
end

function AudioController.GetBaseVolume(key: string): number
	local _, _, default = describe(key)
	return baseVolumes[key] or default
end

function AudioController.SetBaseVolume(key: string, volume: number)
	if volume ~= volume then
		return
	end
	baseVolumes[key] = math.clamp(math.floor(volume * 100 + 0.5) / 100, 0, 1)
	local preview = previews[key]
	if preview then
		preview.Volume = baseVolumes[key]
	end
end

function AudioController.ResetMix()
	resetMix()
	for key, preview in previews do
		preview.Volume = baseVolumes[key] or 0
	end
end

-- Isolated preview: one Sound per key at most (bounded), 2D, bypasses gameplay throttles.
function AudioController.Preview(key: string)
	local id, category = describe(key)
	if id == "" then
		return
	end
	local preview = previews[key]
	if not preview then
		local created = Instance.new("Sound")
		created.Name = "Preview_" .. key
		created.SoundId = id
		created.SoundGroup = groups[category]
		created.Looped = AudioConfig.Sounds[key] == nil
		created.Parent = SoundService
		preview = created
		previews[key] = created
	end
	assert(preview, "preview")
	preview.Volume = baseVolumes[key] or 0
	preview.TimePosition = 0
	preview:Play()
end

function AudioController.StopPreview(key: string)
	local preview = previews[key]
	if preview then
		preview:Stop()
	end
end

function AudioController.IsPreviewing(key: string): boolean
	local preview = previews[key]
	return preview ~= nil and preview.IsPlaying
end

-- "Playing" status of a key in gameplay (any busy pool slot or the current loop).
function AudioController.IsPlayingInGame(key: string): boolean
	for _, slot in pool do
		if slot.busy and slot.key == key then
			return true
		end
	end
	local name = string.match(key, "^Music%.(%a+)$")
	if name and music[name] then
		return music[name].IsPlaying and music[name].Volume > 0
	end
	name = string.match(key, "^Ambient%.(%a+)$")
	if name and ambient[name] then
		return ambient[name].IsPlaying and ambient[name].Volume > 0
	end
	return false
end

function AudioController.StopAllPreviews()
	for _, preview in previews do
		preview:Stop()
	end
end

function AudioController.SetMuteMusic(muted: boolean)
	muteMusic = muted
end

function AudioController.SetMuteAmbience(muted: boolean)
	muteAmbience = muted
end

function AudioController.GetMutes(): (boolean, boolean)
	return muteMusic, muteAmbience
end

-- Solo: only `key` is audible (gameplay one-shots, other loops and previews are muted).
function AudioController.SetSolo(key: string?)
	soloKey = key
	if key then
		for other, preview in previews do
			if other ~= key then
				preview:Stop()
			end
		end
	end
end

function AudioController.GetSolo(): string?
	return soloKey
end

-- Clean, copyable mix configuration.
function AudioController.ExportMix(): string
	local lines = { "-- ARMAGEDDON audio mix (session export – base volumes, Config/Audio)" }
	for _, key in AudioController.GetMixKeys() do
		local _, _, default = describe(key)
		local value = baseVolumes[key] or default
		local note = if math.abs(value - default) > 1e-6 then string.format("  -- was %.2f", default) else ""
		table.insert(lines, string.format("%s = %.2f,%s", key, value, note))
	end
	return table.concat(lines, "\n")
end

function AudioController.SetDebug(enabled: boolean)
	debugMode = enabled
	print("[AudioDebug] live audio event output " .. (if enabled then "ON" else "OFF"))
end

function AudioController.IsDebug(): boolean
	return debugMode
end

function AudioController.PrintCounters()
	local keys = {}
	for reason in log.counts do
		table.insert(keys, reason)
	end
	table.sort(keys)
	local parts = {}
	for _, reason in keys do
		table.insert(parts, string.format("%s=%d", reason, log.counts[reason]))
	end
	local busy = 0
	for _, slot in pool do
		if slot.busy then
			busy += 1
		end
	end
	print(
		string.format(
			"[AudioDebug] counters: %s | pool %d/%d busy | ducking music %.2f ambient %.2f low %.2f",
			if #parts > 0 then table.concat(parts, ", ") else "none",
			busy,
			#pool,
			AudioMath.duckMultiplier(ducker, "music", os.clock()),
			AudioMath.duckMultiplier(ducker, "ambient", os.clock()),
			AudioMath.duckMultiplier(ducker, "low", os.clock())
		)
	)
end

function AudioController.PrintRecent(count: number?)
	local n = math.min(count or 40, #log.entries)
	print(string.format("[AudioDebug] last %d audio events (newest last):", n))
	local now = os.clock()
	for index = #log.entries - n + 1, #log.entries do
		local e = log.entries[index]
		local status = if not e.started
			then "REJECTED " .. tostring(e.reason)
			elseif e.interrupted then "interrupted"
			elseif e.completed then "completed"
			else "playing"
		print(string.format("  -%5.1fs  %-22s %-12s vol %.2f  %s", now - e.time, e.key, status, e.volume, e.source))
	end
end

-- Studio: tries every hook once (bypassing nothing – shows real gameplay behaviour).
local function audioTest()
	local keys = {}
	for key in AudioConfig.Sounds do
		table.insert(keys, key)
	end
	table.sort(keys)
	local character = Players.LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local position = if root then root.Position else Vector3.zero
	for index, key in keys do
		task.delay(index * 0.6, function()
			print("[Audio] test: " .. key)
			playNow(key, position, "DevPanel:AudioTest")
		end)
	end
end

-- Lifecycle ------------------------------------------------------------------------------------

function AudioController.Init()
	for _, category in AudioConfig.Categories do
		local group = Instance.new("SoundGroup")
		group.Name = "Armageddon" .. category
		group.Parent = SoundService
		groups[category] = group
	end
	applyGroupVolumes()
	SettingsController.OnChanged(function(kind)
		if kind == "Volume" then
			applyGroupVolumes()
		end
	end)
	SettingsController.SetClickSound(function()
		AudioController.Play("UIClick")
	end)
	SettingsController.SetOpenSound(function()
		AudioController.Play("UIOpen")
	end)
	DevPanelController.SetClientHandler("AudioTest", audioTest)
	DevPanelController.SetClientHandler("AudioDebugToggle", function()
		AudioController.SetDebug(not debugMode)
	end)
	DevPanelController.SetClientHandler("AudioPrintRecent", function()
		AudioController.PrintCounters()
		AudioController.PrintRecent(40)
	end)
end

function AudioController.Start()
	for i = 1, AudioConfig.PoolSize do
		local attachment = Instance.new("Attachment")
		attachment.Name = "AudioSource" .. i
		attachment.Parent = workspace.Terrain
		local sound = Instance.new("Sound")
		sound.Name = "OneShot" .. i
		sound.RollOffMode = Enum.RollOffMode.InverseTapered
		sound.Parent = SoundService
		local slot: PoolSlot = {
			sound = sound,
			attachment = attachment,
			busy = false,
			rank = 0,
			key = "",
			startedAt = 0,
			entry = nil,
			baseVolume = 0,
			low = false,
		}
		-- One connection per pool slot, created once (not per play).
		sound.Ended:Connect(function()
			finishSlot(slot, false)
		end)
		table.insert(pool, slot)
	end
	local loops: { [string]: Sound } = {}
	for name, entry in AudioConfig.Music do
		local sound = makeLoop("Music" .. name, entry)
		if sound then
			music[name] = sound
			loops["Music." .. name] = sound
		end
	end
	for name, entry in AudioConfig.Ambient do
		local sound = makeLoop("Ambient" .. name, entry)
		if sound then
			ambient[name] = sound
			loops["Ambient." .. name] = sound
			sound:Play()
		end
	end
	task.spawn(preloadAll, loops)
	setMusic("Normal")
	watchPlayer()
	RunService.RenderStepped:Connect(stepListener)
	RunService.Heartbeat:Connect(function()
		local now = os.clock()
		stepSlots(now)
		stepLoops(now)
	end)
	task.spawn(function()
		local state = ReplicatedStorage:WaitForChild("EncounterState")
		local function update()
			onEncounterState(tostring(state:GetAttribute("State") or ""))
		end
		state:GetAttributeChangedSignal("State"):Connect(update)
		update()
	end)
end

-- M10 Studio profiler: busy pooled one-shot voices, pool size, open previews.
function AudioController.GetStats(): { [string]: number }
	local busy = 0
	for _, slot in pool do
		if slot.busy then
			busy += 1
		end
	end
	local previewCount = 0
	for _ in previews do
		previewCount += 1
	end
	return { voicesBusy = busy, voicePool = #pool, previews = previewCount }
end

return AudioController
