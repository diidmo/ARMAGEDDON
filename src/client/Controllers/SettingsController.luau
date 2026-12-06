--!strict
--[[
	SettingsController – player settings (M9; P2.1 redesign). Session-local: Phase 2 still has
	no saved player data, so every value resets to the Config defaults on rejoin.

	Window (UIKit): gear button (top-right) or the O key. Categories:
	  General    camera distance (slider), mouse-wheel zoom (toggle)
	  Graphics   visual quality Low / Medium / High (cosmetic only, Config/Quality)
	  Audio      Master, Music, Combat, Environment, UI volume sliders with percentages
	  Controls   read-only key reference (rebinding is not implemented)
	  Interface  damage numbers, splash damage numbers (toggles)
	Reset to Defaults restores everything. Only functional settings are shown
	(Config/Settings lists the planned ones).

	Other controllers read GetVolume / GetQuality / GetPreset / Get and subscribe with
	OnChanged(kind, key): kinds "Volume", "Quality", "Setting". Clicks on the window are
	"gameProcessed" and never cast skills; the O key is ignored while typing.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local AudioConfig = require(ReplicatedStorage.Shared.Config.Audio)
local QualityConfig = require(ReplicatedStorage.Shared.Config.Quality)
local SettingsConfig = require(ReplicatedStorage.Shared.Config.Settings)
local AudioMath = require(ReplicatedStorage.Shared.Util.AudioMath)
local UIKit = require(script.Parent.Parent.UI.UIKit)
local DevPanelController = require(script.Parent.DevPanelController)
local InputController = require(script.Parent.InputController)

local Theme = UIKit.Theme
local C = Theme.Colors
local SP = Theme.Spacing

local GUI_NAME = "ArmageddonSettings"
local GEAR_NAME = "ArmageddonSettingsButton"
local TOGGLE_KEY = Enum.KeyCode.O
local VOLUME_ORDER = { "Master", "Music", "Combat", "Environment", "UI" }
local VOLUME_HELP = {
	Master = "Scales every sound.",
	Music = "Combat and boss music.",
	Combat = "Skills, hits, enemies and the boss.",
	Environment = "Lava, portals and ambience.",
	UI = "Clicks, level-up and panel sounds.",
}
local QUALITY_HELP = {
	Low = "Fewest particles, no trails or projectile lights, static arena.",
	Medium = "Balanced particles and trails, lighter environment animation.",
	High = "All effects and full environment animation.",
}

type Listener = (kind: string, key: string) -> ()

local SettingsController = {}

local volumes: { [string]: number } = table.clone(AudioConfig.DefaultVolumes) :: any
local quality: string = QualityConfig.Default
local values: { [string]: any } = table.clone(SettingsConfig.Defaults) :: any
local listeners: { Listener } = {}
local window: UIKit.Window? = nil
local refreshers: { () -> () } = {}
local clickCallback: (() -> ())? = nil
local openCallback: (() -> ())? = nil

local function notify(kind: string, key: string)
	for _, listener in listeners do
		local ok, err = pcall(listener, kind, key)
		if not ok then
			warn("[SettingsController] listener error: " .. tostring(err))
		end
	end
end

local function refresh()
	for _, refresher in refreshers do
		refresher()
	end
end

local function click()
	local callback = clickCallback
	if callback then
		callback()
	end
end

-- Public -------------------------------------------------------------------------------------

function SettingsController.GetVolume(key: string): number
	return volumes[key] or 0
end

function SettingsController.SetVolume(key: string, percent: number)
	if volumes[key] == nil then
		return
	end
	volumes[key] = AudioMath.clampPercent(percent)
	notify("Volume", key)
end

function SettingsController.GetQuality(): string
	return quality
end

function SettingsController.GetPreset(): QualityConfig.Preset
	return QualityConfig.Presets[quality] or QualityConfig.Presets[QualityConfig.Default]
end

function SettingsController.SetQuality(name: string)
	if not QualityConfig.Presets[name] or name == quality then
		return
	end
	quality = name
	refresh()
	print("[Settings] Visual quality: " .. name)
	notify("Quality", name)
end

-- General / Interface settings (Config/Settings.Defaults keys).
function SettingsController.Get(key: string): any
	return values[key]
end

function SettingsController.Set(key: string, value: any)
	local default = SettingsConfig.Defaults[key]
	if default == nil or type(value) ~= type(default) or values[key] == value then
		return
	end
	if key == "CameraDistance" then
		local limits = SettingsConfig.CameraDistance
		value = math.clamp(math.floor(value + 0.5), limits.Min, limits.Max)
	end
	values[key] = value
	notify("Setting", key)
end

function SettingsController.ResetDefaults()
	for key, value in AudioConfig.DefaultVolumes do
		SettingsController.SetVolume(key, value)
	end
	SettingsController.SetQuality(QualityConfig.Default)
	for key, value in SettingsConfig.Defaults do
		SettingsController.Set(key, value)
	end
	refresh()
end

function SettingsController.OnChanged(listener: Listener)
	table.insert(listeners, listener)
end

-- AudioController registers its UI click / panel-open sounds here (no require cycle).
function SettingsController.SetClickSound(callback: () -> ())
	clickCallback = callback
end

function SettingsController.SetOpenSound(callback: () -> ())
	openCallback = callback
end

function SettingsController.Toggle()
	local current = window
	if not current then
		return
	end
	current.toggle()
	local sound = if current.isVisible() then openCallback else clickCallback
	if sound then
		sound()
	end
end

-- UI -----------------------------------------------------------------------------------------

local function buildGeneral(page: Frame)
	local camera = UIKit.section(page, "Camera", { order = 1 })
	local limits = SettingsConfig.CameraDistance
	local distanceRow = UIKit.row(camera, "Camera distance", "Target zoom distance (studs).", 1)
	local distance = UIKit.slider(distanceRow, {
		min = limits.Min,
		max = limits.Max,
		step = limits.Step,
		value = values.CameraDistance,
		format = function(v)
			return string.format("%d", v)
		end,
		onChange = function(v)
			SettingsController.Set("CameraDistance", v)
		end,
	})
	local wheelRow = UIKit.row(camera, "Mouse-wheel zoom", "Zoom with the mouse wheel.", 2)
	local wheel = UIKit.toggle(wheelRow, values.WheelZoom, function(on)
		SettingsController.Set("WheelZoom", on)
		click()
	end)
	table.insert(refreshers, function()
		distance.set(values.CameraDistance)
		wheel.set(values.WheelZoom)
	end)
	local session = UIKit.section(page, "Session", { order = 2 })
	UIKit.label(
		session,
		"Settings are kept for this session only and reset when you rejoin. Saved settings arrive with player data persistence.",
		{ size = Theme.TextSize.Small, color = C.TextMuted, wrap = true }
	)
end

local function buildGraphics(page: Frame)
	local section = UIKit.section(page, "Visual quality", {
		order = 1,
		description = "Cosmetic only: never changes gameplay, hitboxes or warnings. Telegraphs stay visible at every level.",
	})
	local help = UIKit.label(section, "", { size = Theme.TextSize.Small, color = C.TextMuted, order = 3 })
	local segmented = UIKit.segmented(section, QualityConfig.Order, quality, function(name)
		SettingsController.SetQuality(name)
		click()
	end)
	segmented.frame.LayoutOrder = 2
	local function render()
		segmented.set(quality)
		help.Text = QUALITY_HELP[quality] or ""
	end
	render()
	table.insert(refreshers, render)
end

local function buildAudio(page: Frame)
	local section = UIKit.section(page, "Volume", { order = 1 })
	for index, key in VOLUME_ORDER do
		local row = UIKit.row(section, key, VOLUME_HELP[key], index)
		local slider = UIKit.slider(row, {
			min = 0,
			max = 100,
			step = SettingsConfig.VolumeStep,
			value = volumes[key],
			onChange = function(v)
				SettingsController.SetVolume(key, v)
			end,
		})
		table.insert(refreshers, function()
			slider.set(volumes[key])
		end)
	end
end

local function buildControls(page: Frame)
	local section = UIKit.section(page, "Key bindings", {
		order = 1,
		description = "Reference only – rebinding is not available yet.",
	})
	for index, entry in SettingsConfig.Controls do
		local row = UIKit.row(section, entry[1], nil, index)
		local key = UIKit.label(row, entry[2], { font = Theme.Fonts.Strong, color = C.GoldBright })
		key.Size = UDim2.fromScale(1, 1)
	end
end

local function buildInterface(page: Frame)
	local section = UIKit.section(page, "Combat text", { order = 1 })
	local numbersRow = UIKit.row(section, "Damage numbers", "Floating numbers on hits.", 1)
	local numbers = UIKit.toggle(numbersRow, values.DamageNumbers, function(on)
		SettingsController.Set("DamageNumbers", on)
		click()
	end)
	local splashRow = UIKit.row(section, "Splash damage numbers", "Numbers for splash hits too.", 2)
	local splash = UIKit.toggle(splashRow, values.SplashNumbers, function(on)
		SettingsController.Set("SplashNumbers", on)
		click()
	end)
	table.insert(refreshers, function()
		numbers.set(values.DamageNumbers)
		splash.set(values.SplashNumbers)
	end)
end

local BUILDERS: { [string]: (Frame) -> () } = {
	General = buildGeneral,
	Graphics = buildGraphics,
	Audio = buildAudio,
	Controls = buildControls,
	Interface = buildInterface,
}

local function build()
	local win = UIKit.window({
		name = GUI_NAME,
		title = "Settings",
		subtitle = "O to open / close",
		width = 720,
		height = 500,
		displayOrder = Theme.DisplayOrder.Settings,
	})
	window = win
	local sidebar = UIKit.new("Frame", {
		BackgroundColor3 = C.Sidebar,
		BorderSizePixel = 0,
		Size = UDim2.new(0, 170, 1, 0),
	}, win.body)
	UIKit.padding(sidebar, SP.M, SP.S)
	UIKit.list(sidebar, false, 2)
	local content = UIKit.new("Frame", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(170, 0),
		Size = UDim2.new(1, -170, 1, -52),
	}, win.body)
	UIKit.padding(content, SP.L)
	local footer = UIKit.new("Frame", {
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -SP.L, 1, -SP.M),
		Size = UDim2.new(1, -170 - SP.L * 2, 0, Theme.Size.ControlHeight),
	}, win.body)
	local footerLayout = UIKit.list(footer, true, SP.S)
	footerLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	UIKit.button(footer, "Reset to Defaults", {
		variant = "danger",
		width = UDim.new(0, 150),
		order = 1,
		tooltip = "Restore every setting in every category.",
		onClick = function()
			SettingsController.ResetDefaults()
			click()
			UIKit.toast(win.frame, "All settings restored to defaults", "success")
		end,
	})
	UIKit.button(footer, "Close", {
		variant = "primary",
		width = UDim.new(0, 100),
		order = 2,
		onClick = SettingsController.Toggle,
	})

	local pages: { [string]: ScrollingFrame } = {}
	local buttons: { [string]: TextButton } = {}
	local current = SettingsConfig.Categories[1]
	local function show(name: string)
		current = name
		for key, page in pages do
			page.Visible = key == name
		end
		for key, button in buttons do
			local active = key == name
			button.BackgroundColor3 = if active then C.SurfaceRaised else C.Sidebar
			button.TextColor3 = if active then C.GoldBright else C.TextMuted
			button.FontFace = if active then Theme.Fonts.Strong else Theme.Fonts.Body
		end
	end
	for index, name in SettingsConfig.Categories do
		local button = UIKit.new("TextButton", {
			LayoutOrder = index,
			Size = UDim2.new(1, 0, 0, 36),
			BackgroundColor3 = C.Sidebar,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			TextSize = Theme.TextSize.Body + 1,
			TextXAlignment = Enum.TextXAlignment.Left,
			Text = "    " .. name,
		}, sidebar)
		UIKit.corner(button, Theme.Radius.S)
		button.MouseEnter:Connect(function()
			if current ~= name then
				button.BackgroundColor3 = C.Surface
			end
		end)
		button.MouseLeave:Connect(function()
			if current ~= name then
				button.BackgroundColor3 = C.Sidebar
			end
		end)
		button.Activated:Connect(function()
			show(name)
			click()
		end)
		buttons[name] = button
		local page = UIKit.scroll(content)
		page.Visible = false
		pages[name] = page
		BUILDERS[name](page)
	end
	show(current)

	-- Gear button (top-right).
	local gearGui = UIKit.screen(GEAR_NAME, Theme.DisplayOrder.Hud + 5)
	local gear = UIKit.iconButton(gearGui, "⚙", "Settings (O)", SettingsController.Toggle)
	gear.AnchorPoint = Vector2.new(1, 0)
	gear.Position = UDim2.new(1, -12, 0, 12)
	gear.Size = UDim2.fromOffset(36, 36)
	gear.TextSize = 22
	gear.TextColor3 = C.Gold
end

function SettingsController.Init()
	DevPanelController.SetClientHandler("Quality", function(name)
		if type(name) == "string" then
			SettingsController.SetQuality(name)
		end
	end)
end

function SettingsController.Start()
	build()
	refresh()
	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if gameProcessed or InputController.IsTyping() then
			return
		end
		if input.KeyCode == TOGGLE_KEY then
			SettingsController.Toggle()
		end
	end)
end

return SettingsController
