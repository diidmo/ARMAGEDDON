--!strict
--[[
	SettingsController – audio volumes and visual quality (M9). Session-local (Phase 1 has no
	saved settings): every value resets to the Config defaults on rejoin.

	Panel: the gear button (top-right) or the O key toggles it. Five volume rows (Master, Music,
	Combat, Environment, UI) with -/+ buttons in Config/Audio.VolumeStep steps, and a quality
	row (Low / Medium / High). Buttons are GUI buttons, so clicks are "gameProcessed" and never
	cast skills; the O key is ignored while typing.

	Other controllers read GetVolume / GetQuality / GetPreset and subscribe with OnChanged.
	Quality is cosmetic only (Config/Quality).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local AudioConfig = require(ReplicatedStorage.Shared.Config.Audio)
local HUDConfig = require(ReplicatedStorage.Shared.Config.HUD)
local QualityConfig = require(ReplicatedStorage.Shared.Config.Quality)
local AudioMath = require(ReplicatedStorage.Shared.Util.AudioMath)
local DevPanelController = require(script.Parent.DevPanelController)
local InputController = require(script.Parent.InputController)

local GUI_NAME = "ArmageddonSettings"
local TOGGLE_KEY = Enum.KeyCode.O
local VOLUME_ORDER = { "Master", "Music", "Combat", "Environment", "UI" }
local C = HUDConfig.Colors
local F = HUDConfig.Fonts

type Listener = (kind: string, key: string) -> ()

local SettingsController = {}

local volumes: { [string]: number } = table.clone(AudioConfig.DefaultVolumes) :: any
local quality: string = QualityConfig.Default
local listeners: { Listener } = {}
local panel: Frame? = nil
local valueLabels: { [string]: TextLabel } = {}
local qualityButtons: { [string]: TextButton } = {}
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
	for key, labelObject in valueLabels do
		labelObject.Text = string.format("%d%%", volumes[key] or 0)
	end
	for name, button in qualityButtons do
		local selected = name == quality
		button.BackgroundColor3 = if selected then C.GoldDim else C.Panel
		button.TextColor3 = if selected then C.PanelDark else C.Text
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
	refresh()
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
	local frame = panel
	if frame then
		frame.Visible = not frame.Visible
		local sound = if frame.Visible then openCallback else clickCallback
		if sound then
			sound()
		end
	end
end

-- UI -----------------------------------------------------------------------------------------

local function textButton(text: string, size: UDim2, parent: Instance): TextButton
	local button = Instance.new("TextButton")
	button.Size = size
	button.BackgroundColor3 = C.Panel
	button.BorderSizePixel = 0
	button.FontFace = F.Numbers
	button.TextSize = 16
	button.TextColor3 = C.Text
	button.Text = text
	button.AutoButtonColor = true
	button.Parent = parent
	local stroke = Instance.new("UIStroke")
	stroke.Color = C.GoldDim
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = button
	return button
end

local function textLabel(text: string, size: UDim2, parent: Instance, align: Enum.TextXAlignment?): TextLabel
	local labelObject = Instance.new("TextLabel")
	labelObject.Size = size
	labelObject.BackgroundTransparency = 1
	labelObject.FontFace = F.Body
	labelObject.TextSize = 16
	labelObject.TextColor3 = C.Text
	labelObject.TextXAlignment = align or Enum.TextXAlignment.Left
	labelObject.Text = text
	labelObject.Parent = parent
	return labelObject
end

local function build(): ScreenGui
	local gui = Instance.new("ScreenGui")
	gui.Name = GUI_NAME
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 15

	local gear = textButton("⚙", UDim2.fromOffset(36, 36), gui)
	gear.Name = "SettingsButton"
	gear.AnchorPoint = Vector2.new(1, 0)
	gear.Position = UDim2.new(1, -12, 0, 12)
	gear.TextSize = 22
	gear.BackgroundTransparency = 0.2
	gear.Activated:Connect(SettingsController.Toggle)

	local frame = Instance.new("Frame")
	frame.Name = "Panel"
	frame.AnchorPoint = Vector2.new(1, 0)
	frame.Position = UDim2.new(1, -12, 0, 56)
	frame.Size = UDim2.fromOffset(280, 0)
	frame.AutomaticSize = Enum.AutomaticSize.Y
	frame.BackgroundColor3 = C.PanelDark
	frame.BackgroundTransparency = 0.08
	frame.BorderSizePixel = 0
	frame.Visible = false
	frame.Parent = gui
	panel = frame
	local stroke = Instance.new("UIStroke")
	stroke.Color = C.GoldDim
	stroke.Parent = frame
	local padding = Instance.new("UIPadding")
	for _, side in { "PaddingTop", "PaddingBottom", "PaddingLeft", "PaddingRight" } do
		(padding :: any)[side] = UDim.new(0, 10)
	end
	padding.Parent = frame
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = frame

	local title = textLabel("SETTINGS  (O)", UDim2.new(1, 0, 0, 24), frame, Enum.TextXAlignment.Center)
	title.FontFace = F.Title
	title.TextColor3 = C.Gold
	title.LayoutOrder = 0

	for index, key in VOLUME_ORDER do
		local row = Instance.new("Frame")
		row.Name = key
		row.LayoutOrder = index
		row.Size = UDim2.new(1, 0, 0, 28)
		row.BackgroundTransparency = 1
		row.Parent = frame
		textLabel(key, UDim2.new(0.45, 0, 1, 0), row)
		local minus = textButton("-", UDim2.fromOffset(28, 26), row)
		minus.Position = UDim2.new(0.45, 0, 0, 1)
		local value = textLabel("", UDim2.fromOffset(60, 28), row, Enum.TextXAlignment.Center)
		value.Position = UDim2.new(0.45, 30, 0, 0)
		value.FontFace = F.Numbers
		valueLabels[key] = value
		local plus = textButton("+", UDim2.fromOffset(28, 26), row)
		plus.Position = UDim2.new(0.45, 92, 0, 1)
		minus.Activated:Connect(function()
			SettingsController.SetVolume(key, AudioMath.step(volumes[key], -AudioConfig.VolumeStep))
			local click = clickCallback
			if click then
				click()
			end
		end)
		plus.Activated:Connect(function()
			SettingsController.SetVolume(key, AudioMath.step(volumes[key], AudioConfig.VolumeStep))
			local click = clickCallback
			if click then
				click()
			end
		end)
	end

	local qualityTitle = textLabel("Visual quality (cosmetic only)", UDim2.new(1, 0, 0, 22), frame)
	qualityTitle.TextColor3 = C.TextDim
	qualityTitle.TextSize = 14
	qualityTitle.LayoutOrder = 10
	local qualityRow = Instance.new("Frame")
	qualityRow.LayoutOrder = 11
	qualityRow.Size = UDim2.new(1, 0, 0, 28)
	qualityRow.BackgroundTransparency = 1
	qualityRow.Parent = frame
	local rowLayout = Instance.new("UIListLayout")
	rowLayout.FillDirection = Enum.FillDirection.Horizontal
	rowLayout.Padding = UDim.new(0, 6)
	rowLayout.SortOrder = Enum.SortOrder.LayoutOrder
	rowLayout.Parent = qualityRow
	for index, name in QualityConfig.Order do
		local button = textButton(name, UDim2.new(1 / #QualityConfig.Order, -6, 1, 0), qualityRow)
		button.LayoutOrder = index
		button.TextSize = 14
		qualityButtons[name] = button
		button.Activated:Connect(function()
			SettingsController.SetQuality(name)
			local click = clickCallback
			if click then
				click()
			end
		end)
	end

	local note = textLabel("Settings reset when you rejoin.", UDim2.new(1, 0, 0, 18), frame)
	note.TextColor3 = C.TextDim
	note.TextSize = 12
	note.LayoutOrder = 12
	return gui
end

function SettingsController.Init()
	for _, name in QualityConfig.Order do
		DevPanelController.SetClientHandler("Quality" .. name, function()
			SettingsController.SetQuality(name)
		end)
	end
end

function SettingsController.Start()
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local old = playerGui:FindFirstChild(GUI_NAME)
	if old then
		old:Destroy()
	end
	build().Parent = playerGui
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
