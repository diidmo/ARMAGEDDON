--!strict
--[[
	AudioController – client audio architecture (M9). Cosmetic only; the server sends no audio.

	- Categories: one SoundGroup per Config/Audio category (Combat, Environment, UI, Music).
	  Group volume = Master% × Category% (Util/AudioMath.effectiveVolume); each entry adds its
	  own base volume. Changes from SettingsController apply immediately.
	- One-shots: AudioController.Play(key, position?) uses a fixed pool of Sound instances
	  (Config/Audio.PoolSize) – no Sound is created per play. Positional entries play from a
	  pooled Attachment under workspace.Terrain at `position` (3D rolloff); others play 2D.
	  Per-key limits (maxConcurrent, minInterval) throttle AoE hits (Util/AudioMath.tryPlay).
	- Loops: lava and portal ambience, normal and boss music. Music crossfades on
	  EncounterState.State (BossIntro / Boss -> boss music; Victory plays the Victory sting).
	- Missing assets: every id in Config/Audio is EMPTY until a verified asset is chosen. An
	  empty id is skipped silently (no error, no warning spam); a failed load only warns once.
	- Cleanup: one-shots return to the pool when finished; Stop() of everything on character
	  removal is not needed (sounds are short), loops live for the session.
	- Hooks also fire from other controllers through Play(); player damage / death come from the
	  Health / Alive attributes here.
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

type PoolEntry = { sound: Sound, attachment: Attachment, busyUntil: number }

local AudioController = {}

local groups: { [string]: SoundGroup } = {}
local pool: { PoolEntry } = {}
local limiter = AudioMath.newLimiter()
local rng = Random.new()
local warned: { [string]: boolean } = {}
local music: { [string]: Sound } = {}
local ambient: { [string]: Sound } = {}
local currentMusic = ""
local fadeFrom, fadeTo = "", ""
local fadeStarted = 0

local function applyVolumes()
	local master = SettingsController.GetVolume("Master")
	for _, category in AudioConfig.Categories do
		local group = groups[category]
		if group then
			group.Volume = AudioMath.effectiveVolume(master, SettingsController.GetVolume(category), 1)
		end
	end
end

local function warnOnce(key: string, message: string)
	if not warned[key] then
		warned[key] = true
		warn("[AudioController] " .. message)
	end
end

local function freeEntry(now: number): PoolEntry?
	for _, entry in pool do
		if now >= entry.busyUntil then
			return entry
		end
	end
	return nil
end

--[[
	Plays one-shot `key` (Config/Audio.Sounds). position = world position for positional
	entries (ignored otherwise). Returns true if a sound actually started.
]]
function AudioController.Play(key: string, position: Vector3?): boolean
	local entry = AudioConfig.Sounds[key]
	if not entry then
		warnOnce("unknown:" .. key, "unknown sound key " .. key)
		return false
	end
	if entry.id == "" then
		return false -- asset not assigned yet (see docs/DEVELOPMENT.md "Audio assets required")
	end
	local now = os.clock()
	local item = freeEntry(now)
	if not item then
		return false
	end
	if not AudioMath.tryPlay(limiter, key, now, entry.duration, entry.maxConcurrent, entry.minInterval) then
		return false
	end
	local sound = item.sound
	sound:Stop()
	sound.SoundId = entry.id
	sound.Volume = entry.volume
	sound.Looped = false
	sound.PlaybackSpeed = 1 + (rng:NextNumber() * 2 - 1) * entry.pitchVariance
	sound.SoundGroup = groups[entry.category]
	if entry.positional and position then
		item.attachment.WorldPosition = position
		sound.Parent = item.attachment
	else
		sound.Parent = SoundService
	end
	item.busyUntil = now + entry.duration
	sound:Play()
	return true
end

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
	task.spawn(function()
		local ok = pcall(function()
			ContentProvider:PreloadAsync({ sound })
		end)
		if not ok then
			warnOnce("loop:" .. name, "could not preload loop " .. name)
		end
	end)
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

local function stepMusic()
	if fadeTo == "" and fadeFrom == "" then
		return
	end
	local out, incoming = AudioMath.crossfade(os.clock() - fadeStarted, AudioConfig.MusicCrossfade)
	local from, to = music[fadeFrom], music[fadeTo]
	if from then
		from.Volume = AudioConfig.Music[fadeFrom].volume * out
		if out <= 0 then
			from:Stop()
		end
	end
	if to then
		to.Volume = AudioConfig.Music[fadeTo].volume * incoming
	end
	if incoming >= 1 then
		fadeFrom, fadeTo = "", ""
	end
end

local lastEncounterState = ""
local function onEncounterState(state: string)
	if state == lastEncounterState then
		return
	end
	local previous = lastEncounterState
	lastEncounterState = state
	if state == "BossIntro" or state == "Boss" then
		setMusic("Boss")
	else
		setMusic("Normal")
	end
	if state == "Victory" and previous ~= "Victory" then
		AudioController.Play("Victory")
	elseif state == "BossIntro" and previous ~= "BossIntro" then
		AudioController.Play("BossIntro")
	end
end

local function watchPlayer()
	local player = Players.LocalPlayer
	local lastHealth = player:GetAttribute(PlayerAttributes.Health)
	player:GetAttributeChangedSignal(PlayerAttributes.Health):Connect(function()
		local health = player:GetAttribute(PlayerAttributes.Health)
		if type(health) == "number" and type(lastHealth) == "number" and health < lastHealth - 0.5 then
			if player:GetAttribute(PlayerAttributes.Alive) == true then
				AudioController.Play("PlayerDamaged")
			end
		end
		lastHealth = health
	end)
	player:GetAttributeChangedSignal(PlayerAttributes.Alive):Connect(function()
		if player:GetAttribute(PlayerAttributes.Alive) == false then
			AudioController.Play("PlayerDeath")
		end
	end)
end

-- Studio: tries every hook once (sounds with empty ids are listed as missing).
local function audioTest()
	local missing, played = {}, 0
	local keys = {}
	for key in AudioConfig.Sounds do
		table.insert(keys, key)
	end
	table.sort(keys)
	local character = Players.LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local position = if root then root.Position else Vector3.zero
	for index, key in keys do
		if AudioConfig.Sounds[key].id == "" then
			table.insert(missing, key)
		else
			task.delay(index * 0.35, function()
				AudioController.Play(key, position)
			end)
			played += 1
		end
	end
	for name, entry in AudioConfig.Ambient do
		if entry.id == "" then
			table.insert(missing, "Ambient." .. name)
		end
	end
	for name, entry in AudioConfig.Music do
		if entry.id == "" then
			table.insert(missing, "Music." .. name)
		end
	end
	print(
		string.format(
			"[Audio] test: %d sounds queued; missing ids (%d): %s",
			played,
			#missing,
			table.concat(missing, ", ")
		)
	)
end

function AudioController.Init()
	for _, category in AudioConfig.Categories do
		local group = Instance.new("SoundGroup")
		group.Name = "Armageddon" .. category
		group.Parent = SoundService
		groups[category] = group
	end
	applyVolumes()
	SettingsController.OnChanged(function(kind)
		if kind == "Volume" then
			applyVolumes()
		end
	end)
	SettingsController.SetClickSound(function()
		AudioController.Play("UIClick")
	end)
	DevPanelController.SetClientHandler("AudioTest", audioTest)
end

function AudioController.Start()
	SoundService.RolloffScale = 1
	for i = 1, AudioConfig.PoolSize do
		local attachment = Instance.new("Attachment")
		attachment.Name = "AudioSource" .. i
		attachment.Parent = workspace.Terrain
		local sound = Instance.new("Sound")
		sound.RollOffMode = Enum.RollOffMode.InverseTapered
		sound.RollOffMinDistance = AudioConfig.RollOffMin
		sound.RollOffMaxDistance = AudioConfig.RollOffMax
		sound.Parent = SoundService
		table.insert(pool, { sound = sound, attachment = attachment, busyUntil = 0 })
	end
	for name, entry in AudioConfig.Music do
		local sound = makeLoop("Music" .. name, entry)
		if sound then
			music[name] = sound
		end
	end
	for name, entry in AudioConfig.Ambient do
		local sound = makeLoop("Ambient" .. name, entry)
		if sound then
			ambient[name] = sound
			sound.Volume = entry.volume
			sound:Play()
		end
	end
	setMusic("Normal")
	watchPlayer()
	RunService.Heartbeat:Connect(stepMusic)
	task.spawn(function()
		local state = ReplicatedStorage:WaitForChild("EncounterState")
		local function update()
			onEncounterState(tostring(state:GetAttribute("State") or ""))
		end
		state:GetAttributeChangedSignal("State"):Connect(update)
		update()
	end)
end

return AudioController
