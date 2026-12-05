--!strict
-- HUD layout and style. Placeholder visuals; sizes are in pixels at ReferenceHeight and scaled.

local function bold(font: Enum.Font): Font
	return Font.new(Font.fromEnum(font).Family, Enum.FontWeight.Bold)
end

return table.freeze({
	-- Scaling: UI is designed at 1080p and scaled by viewportHeight / ReferenceHeight.
	ReferenceHeight = 1080,
	MinScale = 0.6,
	MaxScale = 1.5,
	BottomMargin = 14,

	FillSharpness = 10, -- orb/XP bar smoothing (0 = instant)

	Colors = table.freeze({
		Panel = Color3.fromRGB(28, 27, 30),
		PanelDark = Color3.fromRGB(16, 15, 17),
		Gold = Color3.fromRGB(212, 178, 108),
		GoldDim = Color3.fromRGB(138, 114, 72),
		Ring = Color3.fromRGB(168, 142, 98),
		Text = Color3.fromRGB(240, 232, 214),
		TextDim = Color3.fromRGB(160, 154, 142),
		Health = Color3.fromRGB(214, 34, 48),
		HealthDark = Color3.fromRGB(70, 6, 12),
		HealthEmpty = Color3.fromRGB(28, 10, 12),
		Mana = Color3.fromRGB(52, 120, 240),
		ManaDark = Color3.fromRGB(10, 28, 92),
		ManaEmpty = Color3.fromRGB(10, 14, 30),
		XpFill = Color3.fromRGB(201, 164, 92),
		XpTrack = Color3.fromRGB(42, 38, 32),
		SlotEmptyIcon = Color3.fromRGB(95, 92, 88),
		Death = Color3.fromRGB(196, 32, 40),
	}),

	Fonts = table.freeze({
		Title = bold(Enum.Font.Merriweather),
		Body = Font.fromEnum(Enum.Font.BuilderSans),
		Numbers = bold(Enum.Font.BuilderSans),
	}),

	-- Level-up feedback (M6). Placeholder visuals. SoundId stays empty until a verified,
	-- licensed asset exists (the controller plays nothing while it is "").
	LevelUp = table.freeze({
		BannerSeconds = 2.6,
		AggregateWindow = 0.6, -- level-ups this close together share one banner
		SoundId = "",
		SoundVolume = 0.6,
		BeamColor = Color3.fromRGB(255, 244, 214),
		BeamHeight = 26,
		BeamWidth = 3.2,
		RingColor = Color3.fromRGB(240, 196, 92),
		RingStartDiameter = 3,
		RingEndDiameter = 16,
		EffectSeconds = 1.1,
	}),

	-- Skill hotbar. icon is placeholder text/emoji until real icons exist (M9).
	Slots = table.freeze({
		{ key = "LMB", icon = "⚡", iconColor = Color3.fromRGB(240, 200, 90) }, -- Holy Bolt (M3)
		{ key = "RMB", icon = "☀", iconColor = Color3.fromRGB(255, 236, 170) }, -- Flame of Judgment (M5)
		{ key = "Q" },
		{ key = "E" },
		{ key = "R" },
		{ key = "F" },
	}),
})
