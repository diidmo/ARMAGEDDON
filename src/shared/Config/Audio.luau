--!strict
--[[
	Audio configuration (M9) [Preliminary]. Documented in docs/BALANCE.md (Audio) and
	docs/TECHNICAL_DESIGN.md. Pure data (no Roblox types) so it is validated by unit tests.

	ASSET IDS: listed in SOUND_IDS / LOOP_IDS below (M9 follow-up: supplied by the project
	owner). An empty or missing id is skipped silently. AudioController preloads every id at
	start and prints one summary line in Output ("[Audio] assets loaded: N/M"), naming any
	asset that failed to load (missing, private, not permitted for this experience, wrong type).
	To change a sound, edit its id here; nothing else needs to change.

	Volumes: effective = Master × Category × entry.volume (all 0..1). Category defaults below;
	players change them in the settings panel (session-local, not saved in Phase 1).

	Entry fields:
	  category      "Combat" | "Environment" | "UI" | "Music"
	  volume        base volume of the entry (0..1)
	  positional    true = played from a world position (3D falloff up to rollOff studs)
	  maxConcurrent at most this many instances playing at once (AoE hit throttling)
	  minInterval   at least this many seconds between two starts
	  duration      seconds an instance counts as playing (concurrency); used when the asset
	                length is unknown (empty ids) and as a cap
	  pitchVariance random ± pitch change per play (0 = none)
]]

export type SoundEntry = {
	id: string,
	category: string,
	volume: number,
	positional: boolean,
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

local function sound(
	category: string,
	volume: number,
	positional: boolean,
	maxConcurrent: number,
	minInterval: number,
	duration: number,
	pitchVariance: number?
): SoundEntry
	return {
		id = "",
		category = category,
		volume = volume,
		positional = positional,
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

local Sounds: { [string]: SoundEntry } = {
	-- Player skills
	HolyBoltCast = sound("Combat", 0.6, true, 4, 0.05, 0.6, 0.06),
	HolyBoltImpact = sound("Combat", 0.5, true, 6, 0.04, 0.5, 0.08),
	FoJBuildup = sound("Combat", 0.5, true, 4, 0.08, 1.2, 0.05),
	FoJImpact = sound("Combat", 0.7, true, 4, 0.06, 1, 0.06),
	CriticalHit = sound("Combat", 0.6, false, 3, 0.08, 0.5, 0.05),
	-- Player state
	PlayerDamaged = sound("Combat", 0.6, false, 2, 0.25, 0.5, 0.05),
	PlayerDeath = sound("Combat", 0.8, false, 1, 1, 3),
	Dodge = sound("Combat", 0.6, false, 2, 0.1, 0.5, 0.05),
	LevelUp = sound("UI", 0.8, false, 1, 0.5, 2.5),
	-- Enemies
	DemonAttack = sound("Combat", 0.45, true, 4, 0.08, 0.6, 0.1),
	DemonDeath = sound("Combat", 0.45, true, 5, 0.05, 0.8, 0.12),
	ImpFireballCast = sound("Combat", 0.45, true, 4, 0.08, 0.6, 0.1),
	EnemyProjectileImpact = sound("Combat", 0.4, true, 4, 0.06, 0.5, 0.1),
	-- Boss
	BossIntro = sound("Combat", 0.9, false, 1, 2, 4),
	BossSlam = sound("Combat", 0.9, true, 1, 0.3, 1.5, 0.04),
	BossCleave = sound("Combat", 0.8, true, 1, 0.3, 1, 0.05),
	BossNova = sound("Combat", 0.8, true, 1, 0.3, 1.5),
	SummonVortex = sound("Combat", 0.45, true, 3, 0.05, 1.2, 0.08),
	SummonEruption = sound("Combat", 0.55, true, 3, 0.05, 1, 0.08),
	PhaseTransition = sound("Combat", 0.9, false, 1, 1, 2.5),
	BossDeath = sound("Combat", 1, true, 1, 2, 4),
	Victory = sound("Music", 0.9, false, 1, 2, 6),
	-- UI
	UIClick = sound("UI", 0.5, false, 3, 0.05, 0.3),
	UIOpen = sound("UI", 0.5, false, 2, 0.1, 0.4),
}
for key, id in SOUND_IDS do
	local entry = Sounds[key]
	assert(entry, "Config/Audio: unknown sound key " .. key)
	entry.id = id
end

-- Looping ambience (played from the arena) and music (crossfaded by encounter state).
local Ambient: { [string]: LoopEntry } = {
	Lava = { id = "", category = "Environment", volume = 0.5 },
	Portals = { id = "", category = "Environment", volume = 0.35 },
}

local Music: { [string]: LoopEntry } = {
	Normal = { id = "", category = "Music", volume = 0.7 },
	Boss = { id = "", category = "Music", volume = 0.8 },
}
for path, id in LOOP_IDS do
	local group, name = string.match(path, "^(%a+)%.(%a+)$")
	local entry = if group == "Ambient" then Ambient[name or ""] elseif group == "Music" then Music[name or ""] else nil
	assert(entry, "Config/Audio: unknown loop " .. path)
	entry.id = id
end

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
	MusicCrossfade = 2, -- seconds between normal and boss music
	RollOffMin = 10, -- positional sounds: full volume within this distance (studs)
	RollOffMax = 140, -- inaudible beyond
	PoolSize = 24, -- Sound instances reused for one-shots (hard cap on simultaneous one-shots)
	MaxOneShotSeconds = 8, -- a pooled Sound is reserved for its real asset length, at most this long
})
