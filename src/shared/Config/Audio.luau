--!strict
--[[
	Audio configuration (M9) [Preliminary]. Documented in docs/BALANCE.md (Audio) and
	docs/TECHNICAL_DESIGN.md. Pure data (no Roblox types) so it is validated by unit tests.

	ASSET IDS: every `id` is EMPTY on purpose. No Roblox audio asset was verified (availability
	and permissions) for this project, so none is invented here. AudioController skips a sound
	with an empty id silently – the game runs without audio until ids are filled in.
	To add a sound: upload or pick an audio asset you have permission to use, then set
	id = "rbxassetid://<number>" on the entry below. Nothing else needs to change.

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

-- Looping ambience (played from the arena) and music (crossfaded by encounter state).
local Ambient: { [string]: LoopEntry } = {
	Lava = { id = "", category = "Environment", volume = 0.5 },
	Portals = { id = "", category = "Environment", volume = 0.35 },
}

local Music: { [string]: LoopEntry } = {
	Normal = { id = "", category = "Music", volume = 0.7 },
	Boss = { id = "", category = "Music", volume = 0.8 },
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
	MusicCrossfade = 2, -- seconds between normal and boss music
	RollOffMin = 10, -- positional sounds: full volume within this distance (studs)
	RollOffMax = 140, -- inaudible beyond
	PoolSize = 24, -- Sound instances reused for one-shots (hard cap on simultaneous one-shots)
})
