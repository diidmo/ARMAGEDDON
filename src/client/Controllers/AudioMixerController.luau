--!strict
--[[
	AudioMixerController – STUDIO ONLY Audio Mixer (M9.1). Opened from the dev panel
	("Audio Mixer"); never built outside Studio.

	One row per configured asset (24 one-shots + 2 music + 2 ambience loops):
	name, asset id, loaded status, category, base volume with − / + (Config/Audio.MixerStep),
	effective volume (Master × Category × base × ducking), gameplay / preview status, and
	Play / Stop / Solo buttons. Previews are isolated (AudioController.Preview: one Sound per
	asset at most, 2D, bypass gameplay throttles; loops loop until stopped).
	Toolbar: Stop All Previews, Mute Music, Mute Ambience, Clear Solo, Reset Mix Defaults,
	Print Mix Config (copyable text in Output), Close.
	Changes apply immediately to gameplay sounds too and are session-local (Config/Audio is the
	source of truth – copy the printed values back to change it permanently).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local AudioConfig = require(ReplicatedStorage.Shared.Config.Audio)
local HUDConfig = require(ReplicatedStorage.Shared.Config.HUD)
local AudioController = require(script.Parent.AudioController)
local DevPanelController = require(script.Parent.DevPanelController)

local GUI_NAME = "ArmageddonAudioMixer"
local ROW_HEIGHT = 24
local C = HUDConfig.Colors
local F = HUDConfig.Fonts

type Row = {
	key: string,
	volume: TextLabel,
	effective: TextLabel,
	loaded: TextLabel,
	status: TextLabel,
	solo: TextButton,
}

local AudioMixerController = {}

local gui: ScreenGui? = nil
local panel: Frame? = nil
local rows: { Row } = {}
local muteMusicButton: TextButton
local muteAmbienceButton: TextButton
local lastRefresh = 0

local function label(parent: Instance, text: string, width: number, x: number, align: Enum.TextXAlignment?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Position = UDim2.fromOffset(x, 0)
	l.Size = UDim2.fromOffset(width, ROW_HEIGHT)
	l.FontFace = F.Body
	l.TextSize = 13
	l.TextColor3 = C.Text
	l.TextXAlignment = align or Enum.TextXAlignment.Left
	l.TextTruncate = Enum.TextTruncate.AtEnd
	l.Text = text
	l.Parent = parent
	return l
end

local function button(parent: Instance, text: string, width: number, x: number): TextButton
	local b = Instance.new("TextButton")
	b.Position = UDim2.fromOffset(x, 2)
	b.Size = UDim2.fromOffset(width, ROW_HEIGHT - 4)
	b.BackgroundColor3 = C.Panel
	b.BorderSizePixel = 0
	b.FontFace = F.Numbers
	b.TextSize = 13
	b.TextColor3 = C.Text
	b.Text = text
	b.AutoButtonColor = true
	b.Parent = parent
	return b
end

local function refresh()
	local solo = AudioController.GetSolo()
	for _, row in rows do
		local _, _, loaded = AudioController.Describe(row.key)
		row.volume.Text = string.format("%.2f", AudioController.GetBaseVolume(row.key))
		row.effective.Text = string.format("%.3f", AudioController.EffectiveVolume(row.key))
		row.loaded.Text = if loaded == true then "yes" elseif loaded == false then "FAIL" else "…"
		row.loaded.TextColor3 = if loaded == false then Color3.fromRGB(255, 90, 80) else C.Text
		local previewing = AudioController.IsPreviewing(row.key)
		local inGame = AudioController.IsPlayingInGame(row.key)
		row.status.Text = if previewing then "preview" elseif inGame then "playing" else "–"
		row.solo.BackgroundColor3 = if solo == row.key then C.GoldDim else C.Panel
	end
	local muteMusic, muteAmbience = AudioController.GetMutes()
	muteMusicButton.Text = if muteMusic then "Unmute Music" else "Mute Music"
	muteAmbienceButton.Text = if muteAmbience then "Unmute Ambience" else "Mute Ambience"
end

local function build(): ScreenGui
	local screen = Instance.new("ScreenGui")
	screen.Name = GUI_NAME
	screen.ResetOnSpawn = false
	screen.DisplayOrder = 30
	screen.Enabled = false

	local frame = Instance.new("Frame")
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.55, 0.5)
	frame.Size = UDim2.new(0, 760, 0.8, 0)
	frame.BackgroundColor3 = C.PanelDark
	frame.BackgroundTransparency = 0.05
	frame.BorderSizePixel = 0
	frame.Parent = screen
	panel = frame
	local stroke = Instance.new("UIStroke")
	stroke.Color = C.GoldDim
	stroke.Parent = frame

	local title = label(frame, "AUDIO MIXER (Studio only, session-local)", 400, 10, nil)
	title.FontFace = F.Title
	title.TextColor3 = C.Gold
	title.TextSize = 15
	title.Position = UDim2.fromOffset(10, 4)

	-- Toolbar
	local toolbar = Instance.new("Frame")
	toolbar.BackgroundTransparency = 1
	toolbar.Position = UDim2.fromOffset(10, 30)
	toolbar.Size = UDim2.new(1, -20, 0, ROW_HEIGHT)
	toolbar.Parent = frame
	local x = 0
	local function tool(text: string, width: number, action: () -> ()): TextButton
		local b = button(toolbar, text, width, x)
		x += width + 6
		b.Activated:Connect(function()
			action()
			refresh()
		end)
		return b
	end
	tool("Stop All Previews", 120, AudioController.StopAllPreviews)
	muteMusicButton = tool("Mute Music", 100, function()
		local muteMusic = AudioController.GetMutes()
		AudioController.SetMuteMusic(not muteMusic)
	end)
	muteAmbienceButton = tool("Mute Ambience", 110, function()
		local _, muteAmbience = AudioController.GetMutes()
		AudioController.SetMuteAmbience(not muteAmbience)
	end)
	tool("Clear Solo", 80, function()
		AudioController.SetSolo(nil)
	end)
	tool("Reset Mix Defaults", 130, AudioController.ResetMix)
	tool("Print Mix Config", 120, function()
		print(AudioController.ExportMix())
	end)
	tool("Close", 50, function()
		screen.Enabled = false
		AudioController.StopAllPreviews()
		AudioController.SetSolo(nil)
	end)

	-- Header
	local header = Instance.new("Frame")
	header.BackgroundTransparency = 1
	header.Position = UDim2.fromOffset(10, 58)
	header.Size = UDim2.new(1, -20, 0, ROW_HEIGHT)
	header.Parent = frame
	for _, column in
		{
			{ "Sound", 140, 0 },
			{ "Asset id", 130, 142 },
			{ "Loaded", 44, 274 },
			{ "Category", 74, 320 },
			{ "Base", 92, 396 },
			{ "Effective", 60, 490 },
			{ "", 120, 552 },
			{ "Status", 70, 676 },
		}
	do
		local h = label(header, column[1] :: string, column[2] :: number, column[3] :: number, nil)
		h.TextColor3 = C.TextDim
	end

	local list = Instance.new("ScrollingFrame")
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.Position = UDim2.fromOffset(10, 84)
	list.Size = UDim2.new(1, -20, 1, -94)
	list.CanvasSize = UDim2.new()
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	list.ScrollBarThickness = 6
	list.Parent = frame
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list

	for index, key in AudioController.GetMixKeys() do
		local id, category = AudioController.Describe(key)
		local rowFrame = Instance.new("Frame")
		rowFrame.LayoutOrder = index
		rowFrame.Size = UDim2.new(1, -8, 0, ROW_HEIGHT)
		rowFrame.BackgroundTransparency = if index % 2 == 0 then 0.85 else 1
		rowFrame.BackgroundColor3 = C.Panel
		rowFrame.BorderSizePixel = 0
		rowFrame.Parent = list
		label(rowFrame, key, 140, 0, nil)
		local idLabel = label(rowFrame, string.gsub(id, "rbxassetid://", ""), 130, 142, nil)
		idLabel.TextColor3 = C.TextDim
		local loaded = label(rowFrame, "…", 44, 274, nil)
		label(rowFrame, category, 74, 320, nil)
		local minus = button(rowFrame, "−", 24, 396)
		local volume = label(rowFrame, "", 40, 422, Enum.TextXAlignment.Center)
		volume.FontFace = F.Numbers
		local plus = button(rowFrame, "+", 24, 464)
		local effective = label(rowFrame, "", 60, 490, nil)
		local play = button(rowFrame, "Play", 40, 552)
		local stop = button(rowFrame, "Stop", 40, 594)
		local solo = button(rowFrame, "Solo", 36, 636)
		local status = label(rowFrame, "–", 70, 676, nil)
		minus.Activated:Connect(function()
			AudioController.SetBaseVolume(key, AudioController.GetBaseVolume(key) - AudioConfig.MixerStep)
			refresh()
		end)
		plus.Activated:Connect(function()
			AudioController.SetBaseVolume(key, AudioController.GetBaseVolume(key) + AudioConfig.MixerStep)
			refresh()
		end)
		play.Activated:Connect(function()
			AudioController.Preview(key)
			refresh()
		end)
		stop.Activated:Connect(function()
			AudioController.StopPreview(key)
			refresh()
		end)
		solo.Activated:Connect(function()
			if AudioController.GetSolo() == key then
				AudioController.SetSolo(nil)
			else
				AudioController.SetSolo(key)
				AudioController.Preview(key)
			end
			refresh()
		end)
		table.insert(rows, {
			key = key,
			volume = volume,
			effective = effective,
			loaded = loaded,
			status = status,
			solo = solo,
		})
	end
	return screen
end

local function toggle()
	if not RunService:IsStudio() then
		return
	end
	if not gui then
		local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
		local old = playerGui:FindFirstChild(GUI_NAME)
		if old then
			old:Destroy()
		end
		gui = build()
		gui.Parent = playerGui
	end
	local screen = gui :: ScreenGui
	screen.Enabled = not screen.Enabled
	if not screen.Enabled then
		AudioController.StopAllPreviews()
		AudioController.SetSolo(nil)
	end
	refresh()
end

function AudioMixerController.Init()
	if not RunService:IsStudio() then
		return -- never available in a published game
	end
	DevPanelController.SetClientHandler("AudioMixer", toggle)
end

function AudioMixerController.Start()
	if not RunService:IsStudio() then
		return
	end
	-- One refresh loop for the session; does nothing while the mixer is closed.
	RunService.Heartbeat:Connect(function()
		local screen = gui
		if not screen or not screen.Enabled then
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
