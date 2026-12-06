--!strict
--[[
	AudioMixerController – STUDIO ONLY Audio Mixer (M9.1; P2.1: embedded in the developer
	dashboard's "Audio Mixer" tab, built with UIKit). Never built outside Studio.

	One row per configured asset (24 one-shots + 2 music + 2 ambience loops): name (asset id in
	the tooltip), loaded status, category, base volume with − / + (Config/Audio.MixerStep),
	effective volume (Master × Category × base × ducking), Play / Stop / Solo and status.
	Previews are isolated (AudioController.Preview: one Sound per asset at most, 2D, bypass
	gameplay throttles; loops loop until stopped).
	Toolbar: Stop All Previews, Mute Music, Mute Ambience, Clear Solo, Reset Mix Defaults,
	Print Mix Config (copyable text in Output).
	Changes apply immediately to gameplay sounds too and are session-local (Config/Audio is the
	source of truth – copy the printed values back to change it permanently).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local AudioConfig = require(ReplicatedStorage.Shared.Config.Audio)
local UIKit = require(script.Parent.Parent.UI.UIKit)
local AudioController = require(script.Parent.AudioController)
local DevPanelController = require(script.Parent.DevPanelController)

local Theme = UIKit.Theme
local C = Theme.Colors
local ROW_HEIGHT = 28

type Row = {
	key: string,
	volume: TextLabel,
	effective: TextLabel,
	loaded: TextLabel,
	status: TextLabel,
	solo: TextButton,
}

local AudioMixerController = {}

local rows: { Row } = {}
local muteMusicButton: TextButton? = nil
local muteAmbienceButton: TextButton? = nil
local root: Frame? = nil
local lastRefresh = 0

local function isShown(object: GuiObject): boolean
	local current: Instance? = object
	while current and current:IsA("GuiObject") do
		if not (current :: GuiObject).Visible then
			return false
		end
		current = current.Parent
	end
	return current ~= nil
end

local function refresh()
	local solo = AudioController.GetSolo()
	for _, row in rows do
		local _, _, loaded = AudioController.Describe(row.key)
		row.volume.Text = string.format("%.2f", AudioController.GetBaseVolume(row.key))
		row.effective.Text = string.format("%.3f", AudioController.EffectiveVolume(row.key))
		row.loaded.Text = if loaded == true then "yes" elseif loaded == false then "FAIL" else "…"
		row.loaded.TextColor3 = if loaded == false then C.Danger else C.TextMuted
		local previewing = AudioController.IsPreviewing(row.key)
		local inGame = AudioController.IsPlayingInGame(row.key)
		row.status.Text = if previewing then "preview" elseif inGame then "playing" else "–"
		row.status.TextColor3 = if previewing or inGame then C.Success else C.TextFaint
		row.solo.BackgroundColor3 = if solo == row.key then C.Bronze else C.SurfaceRaised
	end
	local muteMusic, muteAmbience = AudioController.GetMutes()
	if muteMusicButton then
		muteMusicButton.Text = if muteMusic then "Unmute Music" else "Mute Music"
	end
	if muteAmbienceButton then
		muteAmbienceButton.Text = if muteAmbience then "Unmute Ambience" else "Mute Ambience"
	end
end

local function cell(parent: Instance, text: string, x: number, width: number, color: Color3?): TextLabel
	local labelObject = UIKit.label(parent, text, {
		size = Theme.TextSize.Small,
		color = color or C.Text,
		width = UDim.new(0, width),
		height = ROW_HEIGHT,
	})
	labelObject.Position = UDim2.fromOffset(x, 0)
	return labelObject
end

local function smallButton(parent: Instance, text: string, x: number, width: number, onClick: () -> ()): TextButton
	local button = UIKit.button(parent, text, {
		width = UDim.new(0, width),
		height = ROW_HEIGHT - 6,
		textSize = Theme.TextSize.Small,
		onClick = function()
			onClick()
			refresh()
		end,
	})
	button.Position = UDim2.fromOffset(x, 3)
	return button
end

local function buildPanel(parent: Frame, context: any)
	root = parent
	-- Toolbar
	local toolbar = UIKit.new("Frame", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, Theme.Size.ControlHeight),
		LayoutOrder = 1,
	}, parent)
	UIKit.list(toolbar, true, Theme.Spacing.S)
	local function tool(text: string, width: number, order: number, action: () -> (), tooltip: string): TextButton
		return UIKit.button(toolbar, text, {
			width = UDim.new(0, width),
			order = order,
			tooltip = tooltip,
			textSize = Theme.TextSize.Small,
			onClick = function()
				action()
				refresh()
			end,
		})
	end
	tool("Stop All Previews", 116, 1, AudioController.StopAllPreviews, "Stop every preview sound.")
	muteMusicButton = tool("Mute Music", 96, 2, function()
		local muteMusic = AudioController.GetMutes()
		AudioController.SetMuteMusic(not muteMusic)
	end, "Session-local mute for music loops.")
	muteAmbienceButton = tool("Mute Ambience", 110, 3, function()
		local _, muteAmbience = AudioController.GetMutes()
		AudioController.SetMuteAmbience(not muteAmbience)
	end, "Session-local mute for ambience loops.")
	tool("Clear Solo", 80, 4, function()
		AudioController.SetSolo(nil)
	end, "Stop soloing.")
	tool("Reset Mix", 80, 5, function()
		AudioController.ResetMix()
		context.feedback("Mix reset to Config/Audio defaults", "success")
	end, "Restore every base volume from Config/Audio.")
	tool("Print Mix Config", 116, 6, function()
		print(AudioController.ExportMix())
		context.feedback("Mix config printed to Output", "success")
	end, "Copyable Config/Audio values in Output.")

	-- Header
	local header = UIKit.new("Frame", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 20),
		LayoutOrder = 2,
	}, parent)
	for _, column in
		{
			{ "Sound", 0, 150 },
			{ "Loaded", 152, 44 },
			{ "Category", 198, 78 },
			{ "Base", 278, 92 },
			{ "Effective", 372, 56 },
			{ "Preview", 430, 128 },
			{ "Status", 562, 60 },
		}
	do
		local h = cell(header, column[1] :: string, column[2] :: number, column[3] :: number, C.TextFaint)
		h.Size = UDim2.fromOffset(column[3] :: number, 20)
	end

	local list = UIKit.new("Frame", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = 3,
	}, parent)
	UIKit.list(list, false, 0)

	for index, key in AudioController.GetMixKeys() do
		local id, category = AudioController.Describe(key)
		local rowFrame = UIKit.new("Frame", {
			LayoutOrder = index,
			Size = UDim2.new(1, 0, 0, ROW_HEIGHT),
			BackgroundTransparency = if index % 2 == 0 then 0.6 else 1,
			BackgroundColor3 = C.SurfaceRaised,
			BorderSizePixel = 0,
		}, list)
		local name = cell(rowFrame, key, 4, 146)
		UIKit.tooltip(name, "Asset id: " .. (if id ~= "" then id else "(empty)"))
		local loaded = cell(rowFrame, "…", 152, 44, C.TextMuted)
		cell(rowFrame, category, 198, 78, C.TextMuted)
		smallButton(rowFrame, "−", 278, 24, function()
			AudioController.SetBaseVolume(key, AudioController.GetBaseVolume(key) - AudioConfig.MixerStep)
		end)
		local volume = cell(rowFrame, "", 304, 40)
		volume.TextXAlignment = Enum.TextXAlignment.Center
		volume.FontFace = Theme.Fonts.Strong
		smallButton(rowFrame, "+", 346, 24, function()
			AudioController.SetBaseVolume(key, AudioController.GetBaseVolume(key) + AudioConfig.MixerStep)
		end)
		local effective = cell(rowFrame, "", 376, 52, C.TextMuted)
		smallButton(rowFrame, "Play", 430, 40, function()
			AudioController.Preview(key)
		end)
		smallButton(rowFrame, "Stop", 472, 40, function()
			AudioController.StopPreview(key)
		end)
		local solo = smallButton(rowFrame, "Solo", 514, 40, function()
			if AudioController.GetSolo() == key then
				AudioController.SetSolo(nil)
			else
				AudioController.SetSolo(key)
				AudioController.Preview(key)
			end
		end)
		local status = cell(rowFrame, "–", 562, 60, C.TextFaint)
		table.insert(rows, {
			key = key,
			volume = volume,
			effective = effective,
			loaded = loaded,
			status = status,
			solo = solo,
		})
	end
	refresh()
end

function AudioMixerController.Init()
	if not RunService:IsStudio() then
		return -- never available in a published game
	end
	DevPanelController.RegisterPanel("Audio Mixer", "Audio Mixer (session-local)", 1, buildPanel)
end

function AudioMixerController.Start()
	if not RunService:IsStudio() then
		return
	end
	-- One refresh loop for the session; does nothing while the mixer is not on screen.
	RunService.Heartbeat:Connect(function()
		local frame = root
		if not frame or not isShown(frame) then
			return
		end
		local now = os.clock()
		if now - lastRefresh >= 0.25 then
			lastRefresh = now
			refresh()
		end
	end)
end

return AudioMixerController
