--!strict
--[[
	Audio configuration (M9, mixing revised in M9.1) [Preliminary]. Documented in
	docs/BALANCE.md (Audio) and docs/TECHNICAL_DESIGN.md. Pure data (no Roblox types) so it is
	validated by unit tests.

	ASSET IDS: listed in SOUND_IDS / LOOP_IDS below (supplied by the project owner). An empty or
	missing id is skipped silently. AudioController preloads every id at start and prints one
	summary line in Output ("[Audio] assets loaded: N/M").

	VOLUME (M9.1): effective = Master% × Category% × base volume × ducking multiplier
	  - Master / Category: the player's settings (SettingsController, session-local).
	  - base volume: per asset, below (`volume`); the Studio Audio Mixer can change it for the
	    session and print the values to copy back here.
	  - ducking: temporary multiplier while an important sound plays (Ducking below); never
	    written back to the player's settings.
	  Positional sounds are additionally attenuated by distance from the listener (the local
	  character, see RollOff profiles). The starting base volumes are PRELIMINARY – they come
	  from the owner's starting list, not from loudness measurements or listening tests.

	Entry fields:
	  category      "Combat" | "Environment" | "UI" | "Music" (which player volume slider)
	  volume        base volume (0..1)
	  priority      "Critical" | "High" | "Normal" | "Low" – pool eviction and slot reservation
	  positional    true = played from a world position (3D)
	  rollOff       RollOff profile name for positional sounds
	  maxConcurrent at most this many starts within `duration` (per-sound throttle, AoE hits)
	  minInterval   at least this many seconds between two starts
	  duration      throttle window (seconds an instance counts against maxConcurrent)
	  pitchVariance random ± pitch change per play (0 = none)
]]

export type SoundEntry = {
	id: string,
	category: string,
	volume: number,
	priority: string,
	positional: boolean,
	rollOff: string,
	maxConcurrent: number,
	minInterval: number,
	duration: number,
	pitchVariance: number,
}

export type LoopEntry = {
	id: string,
	category: string,
	volume: number,
}

export type DuckRule = {
	music: number, -- multiplier for music loops (1 = unchanged)
	ambient: number, -- multiplier for ambience loops
	low: number, -- multiplier for Low-priority one-shots
	fadeIn: number, -- seconds to reach the ducked level
	restore: number, -- seconds to return to full volume after the sound ends
	hold: number, -- seconds held at the ducked level (≈ the sound's length; capped)
}

local function sound(
	category: string,
	volume: number,
	priority: string,
	positional: boolean,
	rollOff: string,
	maxConcurrent: number,
	minInterval: number,
	duration: number,
	pitchVariance: number?
): SoundEntry
	return {
		id = "",
		category = category,
		volume = volume,
		priority = priority,
		positional = positional,
		rollOff = rollOff,
		maxConcurrent = maxConcurrent,
		minInterval = minInterval,
		duration = duration,
		pitchVariance = pitchVariance or 0,
	}
end

-- Owner-supplied asset ids (one-shots). Keys must match entries in Sounds (unit-tested).
local SOUND_IDS: { [string]: string } = {
	HolyBoltCast = "rbxassetid://71623248843389",
	HolyBoltImpact = "rbxassetid://80834797599453",
	FoJBuildup = "rbxassetid://132952152404443",
	FoJImpact = "rbxassetid://85019774575482",
	CriticalHit = "rbxassetid://107471783480019",
	PlayerDamaged = "rbxassetid://94435453990026",
	PlayerDeath = "rbxassetid://110394326463870",
	Dodge = "rbxassetid://97647253887059",
	LevelUp = "rbxassetid://130653821946662",
	DemonAttack = "rbxassetid://73181762974319",
	DemonDeath = "rbxassetid://133627538080017",
	ImpFireballCast = "rbxassetid://82917993332716",
	EnemyProjectileImpact = "rbxassetid://96323419045455",
	BossIntro = "rbxassetid://116782535294613",
	BossSlam = "rbxassetid://102297706488823",
	BossCleave = "rbxassetid://95070493144404",
	BossNova = "rbxassetid://135635914050874",
	SummonVortex = "rbxassetid://94683813796701",
	SummonEruption = "rbxassetid://125068296318482",
	PhaseTransition = "rbxassetid://139511011382749",
	BossDeath = "rbxassetid://109884000949474",
	Victory = "rbxassetid://74359600879553",
	UIClick = "rbxassetid://89365102114350",
	UIOpen = "rbxassetid://81126629557415",
}

-- Owner-supplied asset ids (loops).
local LOOP_IDS: { [string]: string } = {
	["Ambient.Lava"] = "rbxassetid://103793752662230",
	["Ambient.Portals"] = "rbxassetid://120612165682691",
	["Music.Normal"] = "rbxassetid://88947237368107",
	["Music.Boss"] = "rbxassetid://77625915647408",
}

-- stylua: ignore
local Sounds: { [string]: SoundEntry } = {
	--                         category       vol   priority    3D     rollOff   max  interval dur  pitch
	-- Player skills
	HolyBoltCast =          sound("Combat",  0.35, "Normal",   true,  "Skill",  4,  0.05,  0.6, 0.06),
	HolyBoltImpact =        sound("Combat",  0.45, "Normal",   true,  "Skill",  5,  0.05,  0.5, 0.08),
	FoJBuildup =            sound("Combat",  0.55, "Normal",   true,  "Skill",  3,  0.08,  1.0, 0.05),
	FoJImpact =             sound("Combat",  0.85, "High",     true,  "Skill",  3,  0.07,  0.8, 0.06),
	CriticalHit =           sound("Combat",  0.60, "Normal",   false, "Skill",  2,  0.10,  0.5, 0.05),
	-- Player state
	PlayerDamaged =         sound("Combat",  0.65, "High",     false, "Skill",  1,  0.25,  0.5, 0.05),
	PlayerDeath =           sound("Combat",  0.80, "Critical", false, "Skill",  1,  1.00,  3.0, 0),
	Dodge =                 sound("Combat",  0.40, "Normal",   false, "Skill",  2,  0.10,  0.5, 0.05),
	LevelUp =               sound("UI",      0.75, "High",     false, "Skill",  1,  0.50,  2.5, 0),
	-- Enemies
	DemonAttack =           sound("Combat",  0.30, "Low",      true,  "Enemy",  3,  0.10,  0.6, 0.10),
	DemonDeath =            sound("Combat",  0.25, "Low",      true,  "Enemy",  3,  0.08,  0.8, 0.12),
	ImpFireballCast =       sound("Combat",  0.40, "Normal",   true,  "Enemy",  3,  0.10,  0.6, 0.10),
	EnemyProjectileImpact = sound("Combat",  0.45, "Normal",   true,  "Enemy",  3,  0.08,  0.5, 0.10),
	-- Boss
	BossIntro =             sound("Combat",  0.75, "Critical", false, "Boss",   1,  2.00,  4.0, 0),
	BossSlam =              sound("Combat",  0.80, "High",     true,  "Boss",   1,  0.30,  1.5, 0.04),
	BossCleave =            sound("Combat",  0.80, "High",     true,  "Boss",   1,  0.30,  1.0, 0.05),
	BossNova =              sound("Combat",  0.80, "High",     true,  "Boss",   1,  0.30,  1.5, 0),
	SummonVortex =          sound("Combat",  0.35, "Normal",   true,  "Boss",   2,  0.08,  1.2, 0.08),
	SummonEruption =        sound("Combat",  0.50, "Normal",   true,  "Boss",   2,  0.08,  1.0, 0.08),
	PhaseTransition =       sound("Combat",  0.80, "High",     false, "Boss",   1,  1.00,  2.5, 0),
	BossDeath =             sound("Combat",  0.90, "Critical", false, "Boss",   1,  2.00,  4.0, 0),
	Victory =               sound("Music",   0.95, "Critical", false, "Boss",   1,  2.00,  6.0, 0),
	-- UI
	UIClick =               sound("UI",      0.20, "Normal",   false, "Skill",  3,  0.05,  0.3, 0),
	UIOpen =                sound("UI",      0.22, "Normal",   false, "Skill",  2,  0.10,  0.4, 0),
}
for key, id in SOUND_IDS do
	local entry = Sounds[key]
	assert(entry, "Config/Audio: unknown sound key " .. key)
	entry.id = id
end

-- Looping ambience (2D background) and music (crossfaded by encounter state).
local Ambient: { [string]: LoopEntry } = {
	Lava = { id = "", category = "Environment", volume = 0.12 },
	Portals = { id = "", category = "Environment", volume = 0.10 },
}

local Music: { [string]: LoopEntry } = {
	Normal = { id = "", category = "Music", volume = 0.25 },
	Boss = { id = "", category = "Music", volume = 0.30 },
}
for path, id in LOOP_IDS do
	local group, name = string.match(path, "^(%a+)%.(%a+)$")
	local entry = if group == "Ambient" then Ambient[name or ""] elseif group == "Music" then Music[name or ""] else nil
	assert(entry, "Config/Audio: unknown loop " .. path)
	entry.id = id
end

--[[
	RollOff profiles for positional sounds (M9.1). Distances are measured from the LISTENER,
	which AudioController places at the local character (oriented like the camera) instead of
	the camera 70+ studs away. min = full volume within this distance; max = silent beyond.
	  Skill  player skills: audible across the Flame of Judgment range (60 studs)
	  Enemy  nearby enemies clear, distant ones quieter
	  Boss   boss attacks and summons: audible across the whole arena
]]
local RollOff = {
	Skill = { min = 40, max = 200 },
	Enemy = { min = 15, max = 120 },
	Boss = { min = 90, max = 320 },
}

-- Ducking (M9.1): while one of these sounds plays, music / ambience / Low one-shots are
-- reduced and smoothly restored afterwards. Overlapping requests use the lowest multiplier.
local Ducking: { [string]: DuckRule } = {
	Victory = { music = 0.25, ambient = 0.4, low = 0.4, fadeIn = 0.15, restore = 0.8, hold = 5 },
	BossDeath = { music = 0.4, ambient = 0.5, low = 0.4, fadeIn = 0.15, restore = 0.8, hold = 2.5 },
	PlayerDeath = { music = 0.5, ambient = 0.6, low = 0.5, fadeIn = 0.15, restore = 0.8, hold = 2 },
	BossIntro = { music = 0.5, ambient = 0.7, low = 0.7, fadeIn = 0.15, restore = 0.8, hold = 2.5 },
	PhaseTransition = { music = 0.6, ambient = 0.8, low = 0.6, fadeIn = 0.1, restore = 0.6, hold = 1.2 },
}

return table.freeze({
	Categories = table.freeze({ "Combat", "Environment", "UI", "Music" }),
	-- Defaults in percent (0..100), shown and changed in the settings panel.
	DefaultVolumes = table.freeze({
		Master = 80,
		Music = 40,
		Combat = 80,
		Environment = 40,
		UI = 60,
	}),
	VolumeStep = 10, -- percent per +/- click
	Sounds = table.freeze(Sounds),
	Ambient = table.freeze(Ambient),
	Music = table.freeze(Music),
	RollOff = table.freeze(RollOff),
	Ducking = table.freeze(Ducking),
	Priorities = table.freeze({ "Low", "Normal", "High", "Critical" }), -- ascending
	-- Pool slots a priority may occupy at once (free slots only; higher priorities may also
	-- evict the oldest lower-priority sound when the pool is full).
	PriorityMaxSlots = table.freeze({ Low = 8, Normal = 18, High = 24, Critical = 24 }),
	MusicCrossfade = 2, -- seconds between normal and boss music
	PoolSize = 24, -- Sound instances reused for one-shots (hard cap on simultaneous one-shots)
	MaxOneShotSeconds = 8, -- a pooled one-shot is reclaimed after this long at the latest
	VictoryAfterBossDeath = 1.2, -- client-side gap so BossDeath and Victory are both heard
	MixerStep = 0.05, -- Studio Audio Mixer base-volume step
	DiagnosticsCapacity = 200, -- recent audio events kept for the Studio debug tools
	-- Roblox's default character sounds (created by the engine's RbxCharacterSounds LocalScript
	-- inside each character's HumanoidRootPart; older rigs used the Head). They bypass our
	-- SoundGroups and volume settings, so they are disabled (fix after P2.1):
	--   1. StarterPlayerScripts.RbxCharacterSounds is an empty LocalScript (src/player), which
	--      replaces the default script for every character on this client.
	--   2. CharacterSoundController removes any such sound that still appears (safety net).
	-- ARMAGEDDON's own sounds are never parented to characters, so they are unaffected.
	DefaultCharacterSounds = table.freeze({
		Names = table.freeze({
			"Climbing",
			"Died",
			"FreeFalling",
			"GettingUp",
			"Jumping",
			"Landing",
			"Running",
			"Splash",
			"Swimming",
		}),
		Parents = table.freeze({ "HumanoidRootPart", "Head" }),
	}),
})
