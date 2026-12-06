--!strict
--[[
	Player settings (P2.1 Settings redesign) [Preliminary defaults]. Session-local: Phase 2
	still has no saved player data, so settings reset on rejoin (documented in DEVELOPMENT.md).
	Pure data – unit-tested. Volumes live in Config/Audio.DefaultVolumes, visual quality in
	Config/Quality.

	ONLY FUNCTIONAL SETTINGS ARE EXPOSED. Planned (not shown until they work): key rebinding,
	saved settings, language, colour-blind palettes, UI scale.
]]

return table.freeze({
	Categories = table.freeze({ "General", "Graphics", "Audio", "Controls", "Interface" }),

	Defaults = table.freeze({
		CameraDistance = 70, -- = Config/Camera.DefaultDistance
		WheelZoom = true, -- mouse-wheel zoom enabled
		DamageNumbers = true, -- show floating damage numbers
		SplashNumbers = true, -- show damage numbers for splash hits
	}),

	-- Camera distance slider (studs). SettingsController clamps to Config/Camera limits.
	CameraDistance = table.freeze({ Min = 40, Max = 110, Step = 1 }),

	-- Boolean settings (toggle switches).
	Toggles = table.freeze({ "WheelZoom", "DamageNumbers", "SplashNumbers" }),

	VolumeStep = 1, -- slider step in percent

	-- Read-only control reference (Controls category). Rebinding is not implemented.
	Controls = table.freeze({
		{ "Move", "W A S D" },
		{ "Aim", "Mouse" },
		{ "Holy Bolt", "Left Mouse Button" },
		{ "Flame of Judgment", "Right Mouse Button" },
		{ "Dodge", "Space" },
		{ "Inventory", "I" },
		{ "Character sheet", "C" },
		{ "Settings", "O" },
		{ "Zoom", "Mouse Wheel" },
		{ "Developer dashboard (Studio only)", "F4" },
	}),
})
