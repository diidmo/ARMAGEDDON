--!strict
--[[
	EncounterController – Infernal Arena wave UI (top centre) and the "WAVE N" banner.
	Reads the attributes WaveService replicates on ReplicatedStorage.EncounterState:
	State, Wave, Remaining, Total, CountdownEnd (server time). Display only.
	M8: BossIntro shows the boss introduction banner (name + title from Config/Bosses), Boss
	hides this panel (the boss bar from BossController takes the top centre), Victory shows the
	victory banner and "Encounter complete".
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local BossesConfig = require(ReplicatedStorage.Shared.Config.Bosses)
local HUDConfig = require(ReplicatedStorage.Shared.Config.HUD)

local GUI_NAME = "ArmageddonEncounter"
local C = HUDConfig.Colors
local F = HUDConfig.Fonts

local EncounterController = {}

local stateObject: Instance? = nil
local title: TextLabel
local subtitle: TextLabel
local banner: TextLabel
local bannerSub: TextLabel
local panel: Frame
local lastWave = 0
local lastState = ""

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

	panel = Instance.new("Frame")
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

	bannerSub = Instance.new("TextLabel")
	bannerSub.Name = "BannerSubtitle"
	bannerSub.AnchorPoint = Vector2.new(0.5, 0.5)
	bannerSub.Position = UDim2.new(0.5, 0, 0.3, 52)
	bannerSub.Size = UDim2.fromOffset(600, 34)
	bannerSub.BackgroundTransparency = 1
	bannerSub.FontFace = F.Title
	bannerSub.TextSize = 26
	bannerSub.TextColor3 = C.Gold
	bannerSub.TextStrokeColor3 = Color3.new(0, 0, 0)
	bannerSub.TextTransparency = 1
	bannerSub.TextStrokeTransparency = 1
	bannerSub.Text = ""
	bannerSub.Parent = gui

	return gui
end

local function showBanner(text: string, subtitleText: string?, hold: number?, color: Color3?)
	banner.Text = text
	banner.TextColor3 = color or C.Death
	banner.TextTransparency = 0
	banner.TextStrokeTransparency = 0.3
	local info = TweenInfo.new(1.2, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, hold or 1)
	TweenService:Create(banner, info, { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
	bannerSub.Text = subtitleText or ""
	bannerSub.TextTransparency = if subtitleText then 0 else 1
	bannerSub.TextStrokeTransparency = if subtitleText then 0.4 else 1
	TweenService:Create(bannerSub, info, { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
end

local function bossInfo(): (string, string)
	local def = BossesConfig.Definitions[getAttribute("BossId", "")]
	if def then
		return def.displayName, def.title
	end
	return "Boss", ""
end

local function refresh()
	local state = getAttribute("State", "Waiting")
	local wave = getAttribute("Wave", 0)
	local monsterLevel = getAttribute("MonsterLevel", 1)
	panel.Visible = state ~= "Boss"
	local entered = state ~= lastState
	lastState = state
	if state == "BossIntro" then
		local name, bossTitle = bossInfo()
		local seconds = math.max(0, math.ceil(getAttribute("CountdownEnd", 0) - workspace:GetServerTimeNow()))
		title.Text = string.upper(name)
		subtitle.Text = string.format("%s approaches in %d…", bossTitle, seconds)
		if entered then
			showBanner(string.upper(name), bossTitle, 2.2)
		end
		lastWave = wave
		return
	elseif state == "Boss" then
		lastWave = wave
		return
	elseif state == "Victory" then
		local name = bossInfo()
		title.Text = "ENCOUNTER COMPLETE"
		subtitle.Text = string.format("%s has fallen", name)
		if entered then
			showBanner("VICTORY", string.format("%s has fallen", name), 3, C.Gold)
		end
		lastWave = wave
		return
	end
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
