--!strict
--[[
	EncounterController – Infernal Arena wave UI (top centre) and the "WAVE N" banner.
	Reads the attributes WaveService replicates on ReplicatedStorage.EncounterState:
	State, Wave, Remaining, Total, CountdownEnd (server time). Display only.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local HUDConfig = require(ReplicatedStorage.Shared.Config.HUD)

local GUI_NAME = "ArmageddonEncounter"
local C = HUDConfig.Colors
local F = HUDConfig.Fonts

local EncounterController = {}

local stateObject: Instance? = nil
local title: TextLabel
local subtitle: TextLabel
local banner: TextLabel
local lastWave = 0

local function getAttribute(name: string, default: any): any
	local object = stateObject
	local value = if object then object:GetAttribute(name) else nil
	return if value == nil then default else value
end

local function build(): ScreenGui
	local gui = Instance.new("ScreenGui")
	gui.Name = GUI_NAME
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 5

	local panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(0.5, 0)
	panel.Position = UDim2.new(0.5, 0, 0, 12)
	panel.Size = UDim2.fromOffset(300, 62)
	panel.BackgroundColor3 = C.PanelDark
	panel.BackgroundTransparency = 0.25
	panel.BorderSizePixel = 0
	panel.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = panel
	local stroke = Instance.new("UIStroke")
	stroke.Color = C.GoldDim
	stroke.Parent = panel

	title = Instance.new("TextLabel")
	title.BackgroundTransparency = 1
	title.Position = UDim2.fromOffset(0, 6)
	title.Size = UDim2.new(1, 0, 0, 26)
	title.FontFace = F.Title
	title.TextSize = 24
	title.TextColor3 = C.Gold
	title.TextStrokeTransparency = 0.5
	title.Text = "INFERNAL ARENA"
	title.Parent = panel

	subtitle = Instance.new("TextLabel")
	subtitle.BackgroundTransparency = 1
	subtitle.Position = UDim2.fromOffset(0, 34)
	subtitle.Size = UDim2.new(1, 0, 0, 20)
	subtitle.FontFace = F.Body
	subtitle.TextSize = 17
	subtitle.TextColor3 = C.Text
	subtitle.Text = ""
	subtitle.Parent = panel

	banner = Instance.new("TextLabel")
	banner.Name = "Banner"
	banner.AnchorPoint = Vector2.new(0.5, 0.5)
	banner.Position = UDim2.fromScale(0.5, 0.3)
	banner.Size = UDim2.fromOffset(600, 90)
	banner.BackgroundTransparency = 1
	banner.FontFace = F.Title
	banner.TextSize = 64
	banner.TextColor3 = C.Death
	banner.TextStrokeTransparency = 0.3
	banner.TextTransparency = 1
	banner.TextStrokeColor3 = Color3.new(0, 0, 0)
	banner.Parent = gui

	return gui
end

local function showBanner(text: string)
	banner.Text = text
	banner.TextTransparency = 0
	banner.TextStrokeTransparency = 0.3
	local tween = TweenService:Create(
		banner,
		TweenInfo.new(1.2, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, 1),
		{ TextTransparency = 1, TextStrokeTransparency = 1 }
	)
	tween:Play()
end

local function refresh()
	local state = getAttribute("State", "Waiting")
	local wave = getAttribute("Wave", 0)
	local monsterLevel = getAttribute("MonsterLevel", 1)
	if state == "Active" then
		title.Text = string.format("WAVE %d", wave)
		subtitle.Text =
			string.format("Demons remaining: %d  ·  Monster level %d", getAttribute("Remaining", 0), monsterLevel)
		if wave ~= lastWave and wave > 0 then
			showBanner(string.format("WAVE %d", wave))
		end
	elseif state == "Countdown" then
		local seconds = math.max(0, math.ceil(getAttribute("CountdownEnd", 0) - workspace:GetServerTimeNow()))
		local cleared = wave >= getAttribute("StartWave", 1) -- a Studio test wave starts later
		title.Text = if cleared then string.format("WAVE %d CLEARED", wave) else "INFERNAL ARENA"
		local nextLevel = getAttribute("NextMonsterLevel", 1)
		subtitle.Text = string.format("Wave %d (monster level %d) begins in %d", wave + 1, nextLevel, seconds)
	elseif state == "Paused" then
		title.Text = "INFERNAL ARENA"
		subtitle.Text = "Waves paused (dev)"
	else
		title.Text = "INFERNAL ARENA"
		subtitle.Text = "Encounter reset – waiting for a living player"
	end
	lastWave = wave
end

function EncounterController.Start()
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local existing = playerGui:FindFirstChild(GUI_NAME)
	if existing then
		existing:Destroy()
	end
	build().Parent = playerGui

	task.spawn(function()
		stateObject = ReplicatedStorage:WaitForChild("EncounterState")
	end)
	RunService.RenderStepped:Connect(refresh)
end

return EncounterController
