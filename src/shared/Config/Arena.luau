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

	Colors = table.freeze({
		Floor = { 52, 46, 48 },
		FloorAlt = { 40, 35, 38 },
		Wall = { 30, 26, 29 },
		Trim = { 82, 22, 24 },
		Crystal = { 255, 46, 40 },
		Portal = { 255, 70, 30 },
		Lava = { 255, 84, 20 },
		Circle = { 120, 26, 24 },
	}),

	Lighting = table.freeze({
		ClockTime = 0.2,
		Brightness = 1.6,
		Ambient = { 70, 34, 36 },
		OutdoorAmbient = { 88, 46, 46 },
		FogColor = { 46, 10, 12 },
		AtmosphereDensity = 0.32,
		BloomIntensity = 0.7,
		ColorTint = { 255, 222, 214 },
	}),

	Waves = table.freeze({
		BaseEnemies = 5, -- wave 1
		EnemiesPerWave = 5, -- added per wave (wave 10 = 50)
		EnemyId = "LesserDemon",
		FirstWaveDelay = 5, -- seconds after a player is in the arena
		WaveDelay = 6, -- seconds between a cleared wave and the next
		RestartDelay = 3, -- seconds after a respawn before wave 1 restarts
		MaxActiveWaveEnemies = 60, -- remaining wave enemies queue until there is room
		SpawnInterval = 0.25, -- seconds between spawn batches
		SpawnBatch = 4, -- enemies per batch
	}),
})
