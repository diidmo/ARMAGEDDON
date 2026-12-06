--!strict
--[[
	Infernal Arena layout, look and wave rules [Preliminary]. Documented in docs/BALANCE.md.
	The arena is built from code by ArenaService (no binary place file), centred on the origin.
]]

return table.freeze({
	Size = 200, -- square playable floor, studs per side
	FloorY = 0, -- top surface of the floor
	FloorThickness = 4,
	WallHeight = 6, -- low so walls never hide the player from the isometric camera
	PillarHeight = 16, -- corner and portal pillars
	LavaWidth = 14, -- glowing moat outside the walls (decoration)
	WallThickness = 6,
	TileSize = 25, -- floor is built from tiles of this size with slight colour variation
	CenterRadius = 14, -- raised summoning circle in the middle (player spawn)

	-- Demonic portals (enemy spawn points), positions on the floor (X, Z).
	Portals = {
		{ x = 0, z = -88 },
		{ x = 88, z = 0 },
		{ x = 0, z = 88 },
		{ x = -88, z = 0 },
	},
	PortalSpawnJitter = 10, -- random spread around a portal
	SpawnEdgeMargin = 6, -- spawns stay this far inside the walls
	WalkableInset = 2, -- enemies are kept this far inside the walls
	MinSpawnDistance = 30, -- never spawn closer than this to a living player

	Crystals = 14, -- glowing infernal crystal clusters along the edges
	-- M9 static polish (decoration only: CanCollide/CanQuery false, outside the combat space)
	WallSpikeSpacing = 12, -- studs between spikes on top of the walls
	WallRuneSpacing = 25, -- glowing rune plates on the inner wall faces
	LavaCrustPieces = 18, -- dark crust plates floating in the moat
	Contrast = 0.16, -- ColorCorrection contrast (was 0.12)

	Colors = table.freeze({
		Floor = { 52, 46, 48 },
		FloorAlt = { 40, 35, 38 },
		Wall = { 30, 26, 29 },
		Trim = { 82, 22, 24 },
		-- M9: crystals shifted from pure red to magenta-crimson so red attack telegraphs stay
		-- the only saturated red on the floor.
		Crystal = { 214, 40, 104 },
		Portal = { 255, 70, 30 },
		Lava = { 255, 84, 20 },
		Circle = { 120, 26, 24 },
		-- M9 arena polish
		LavaCrust = { 46, 22, 18 },
		Border = { 66, 58, 58 },
		Rune = { 255, 150, 60 },
		Spike = { 22, 18, 20 },
	}),

	-- M5 visibility pass (owner feedback: M4 arena too dark). Dusk light instead of night,
	-- brighter ambient, lighter fog, slight exposure boost. The crimson mood stays.
	Lighting = table.freeze({
		ClockTime = 17.4, -- low red-orange sun (was 0.2 = night)
		Brightness = 2.4, -- was 1.6
		ExposureCompensation = 0.3,
		Ambient = { 118, 72, 70 }, -- was 70, 34, 36
		OutdoorAmbient = { 138, 92, 88 }, -- was 88, 46, 46
		FogColor = { 46, 10, 12 },
		AtmosphereDensity = 0.22, -- was 0.32
		BloomIntensity = 0.7,
		ColorTint = { 255, 234, 226 }, -- was 255, 222, 214
	}),

	Waves = table.freeze({
		BaseEnemies = 5, -- wave 1
		EnemiesPerWave = 5, -- added per wave (wave 10 = 50)
		EnemyId = "LesserDemon", -- default type (dev spawns, fallback)
		-- M7 [Preliminary] wave composition: the LAST entry with fromWave <= wave applies.
		-- Shares are fractions of the wave's total (largest-remainder rounding); any enemy type
		-- in Config/Enemies can be listed. Wave 3: 12 demons + 3 imps, wave 5: 20 + 5.
		Composition = {
			{ fromWave = 1, shares = { { id = "LesserDemon", share = 1 } } },
			{
				fromWave = 3,
				shares = { { id = "LesserDemon", share = 0.8 }, { id = "InfernalImp", share = 0.2 } },
			},
		},
		-- [Preliminary prototype rule] monster level = wave number × MonsterLevelPerWave
		-- (clamped to Config/Enemies.Scaling). Wave enemies award XP; enemy count is unchanged.
		MonsterLevelPerWave = 1,
		AwardExperience = true,
		FirstWaveDelay = 5, -- seconds after a player is in the arena
		WaveDelay = 6, -- seconds between a cleared wave and the next
		RestartDelay = 3, -- seconds after a respawn before wave 1 restarts
		-- M8 [Preliminary prototype rule]: clearing this wave starts the boss encounter instead
		-- of the next wave. Victory completes the prototype encounter (restart: dev panel, or
		-- every player dying, which uses the normal reset rule).
		BossAfterWave = 10,
		BossId = "Gatekeeper",
		BossIntroSeconds = 3.5, -- introduction banner before the boss rises
		MaxActiveWaveEnemies = 60, -- remaining wave enemies queue until there is room
		SpawnInterval = 0.25, -- seconds between spawn batches
		SpawnBatch = 4, -- enemies per batch
	}),
})
