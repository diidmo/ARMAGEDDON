--!strict
--[[
	UITheme – ARMAGEDDON UI design tokens (P2.1). The single source for colours, spacing,
	typography, radii, sizes and interaction states used by Client/UI/UIKit components.
	Documented in docs/TECHNICAL_DESIGN.md (UI design system).

	Direction: dark charcoal / obsidian surfaces, restrained gold and bronze accents, subtle
	borders and gradients, readable type, comfortable spacing, short subtle transitions.
	Foundation for the future inventory, equipment, crafting, passive tree, rune and Celestial
	Ascension interfaces.
]]

local function bold(font: Enum.Font): Font
	return Font.new(Font.fromEnum(font).Family, Enum.FontWeight.Bold)
end

local function semibold(font: Enum.Font): Font
	return Font.new(Font.fromEnum(font).Family, Enum.FontWeight.SemiBold)
end

return table.freeze({
	Colors = table.freeze({
		Backdrop = Color3.fromRGB(8, 8, 10), -- full-screen dim behind modal windows
		Window = Color3.fromRGB(18, 17, 20), -- obsidian
		WindowTop = Color3.fromRGB(26, 24, 28), -- gradient top
		Surface = Color3.fromRGB(28, 27, 31), -- cards, sections
		SurfaceRaised = Color3.fromRGB(38, 36, 41), -- controls
		SurfaceHover = Color3.fromRGB(50, 47, 53),
		SurfacePressed = Color3.fromRGB(22, 21, 24),
		Sidebar = Color3.fromRGB(14, 13, 16),
		Border = Color3.fromRGB(62, 56, 48),
		BorderStrong = Color3.fromRGB(110, 92, 62),
		Gold = Color3.fromRGB(212, 178, 108),
		GoldBright = Color3.fromRGB(236, 206, 140),
		Bronze = Color3.fromRGB(150, 110, 70),
		Text = Color3.fromRGB(236, 230, 218),
		TextMuted = Color3.fromRGB(160, 154, 144),
		TextFaint = Color3.fromRGB(110, 106, 100),
		TextOnAccent = Color3.fromRGB(24, 20, 14),
		Success = Color3.fromRGB(120, 196, 120),
		Warning = Color3.fromRGB(230, 180, 80),
		Danger = Color3.fromRGB(214, 74, 64),
		Info = Color3.fromRGB(120, 160, 230),
		Track = Color3.fromRGB(48, 45, 50),
	}),

	Fonts = table.freeze({
		Title = bold(Enum.Font.Merriweather),
		Heading = semibold(Enum.Font.BuilderSans),
		Body = Font.fromEnum(Enum.Font.BuilderSans),
		Strong = bold(Enum.Font.BuilderSans),
		Mono = Font.fromEnum(Enum.Font.RobotoMono),
	}),

	TextSize = table.freeze({
		Title = 18,
		Heading = 15,
		Body = 14,
		Small = 12,
	}),

	Spacing = table.freeze({ XS = 4, S = 6, M = 10, L = 14, XL = 20 }),
	Radius = table.freeze({ S = 4, M = 6, L = 8 }),

	Size = table.freeze({
		ControlHeight = 30, -- buttons, inputs, dropdowns
		RowHeight = 34, -- labelled setting rows
		HeaderHeight = 40, -- window title bar
		SidebarWidth = 190,
		IconButton = 26,
		SliderTrack = 6,
		SliderKnob = 16,
		ToggleWidth = 40,
		ToggleHeight = 22,
	}),

	-- Interaction states (transparency of the hover overlay / tween timing).
	Motion = table.freeze({
		Fast = 0.08, -- hover, press
		Normal = 0.15, -- toggles, collapse arrows
	}),

	-- Screen scaling: UI designed at 1080p, scaled by viewport height within these limits.
	ReferenceHeight = 1080,
	MinScale = 0.7,
	MaxScale = 1.25,

	-- Display orders (keeps windows from overlapping incorrectly).
	DisplayOrder = table.freeze({ Hud = 10, Settings = 40, DevDashboard = 30, Overlay = 60 }),
})
