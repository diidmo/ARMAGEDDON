--!strict
--[[
	LevelUpController – level-up feedback (M6). Visual only; the server owns levels.

	LevelUp(userId, newLevel, levelsGained) arrives once per XP reward (several levels from one
	reward are already one event). For ANY player: a white-gold light beam and an expanding
	golden ring at their character. For the local player: a "LEVEL UP" banner; events within
	Config/HUD.LevelUp.AggregateWindow of an open banner merge into it (e.g. "+3 levels").
	Sound hook: plays Config/HUD.LevelUp.SoundId only if one is configured (empty for now).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local ExperienceConfig = require(ReplicatedStorage.Shared.Config.Experience)
local HUDConfig = require(ReplicatedStorage.Shared.Config.HUD)
local Net = require(ReplicatedStorage.Shared.Net)

local GUI_NAME = "ArmageddonLevelUp"
local CFG = HUDConfig.LevelUp
local C = HUDConfig.Colors
local F = HUDConfig.Fonts

local LevelUpController = {}

local player = Players.LocalPlayer
local banner: Frame
local titleLabel: TextLabel
local detailLabel: TextLabel
local bannerScale: UIScale
local bannerLevels = 0
local bannerShownAt = -math.huge
local bannerToken = 0
local effectsFolder: Folder

local function neonPart(name: string, color: Color3, size: Vector3, cframe: CFrame): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.Neon
	part.Color = color
	part.Size = size
	part.CFrame = cframe
	part.Parent = effectsFolder
	return part
end

local function playEffect(character: Model)
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return
	end
	local ground = root.Position - Vector3.new(0, 3, 0)
	local seconds = CFG.EffectSeconds
	local info = TweenInfo.new(seconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

	-- Vertical white-gold beam (cylinder axis is X, so rotate it upright).
	local beam = neonPart(
		"LevelUpBeam",
		CFG.BeamColor,
		Vector3.new(CFG.BeamHeight, CFG.BeamWidth, CFG.BeamWidth),
		CFrame.new(ground + Vector3.new(0, CFG.BeamHeight / 2, 0)) * CFrame.Angles(0, 0, math.rad(90))
	)
	beam.Shape = Enum.PartType.Cylinder
	beam.Transparency = 0.15
	TweenService:Create(beam, info, {
		Transparency = 1,
		Size = Vector3.new(CFG.BeamHeight, CFG.BeamWidth * 0.2, CFG.BeamWidth * 0.2),
	}):Play()

	-- Flat golden ring expanding on the ground.
	local ring = neonPart(
		"LevelUpRing",
		CFG.RingColor,
		Vector3.new(0.2, CFG.RingStartDiameter, CFG.RingStartDiameter),
		CFrame.new(ground + Vector3.new(0, 0.15, 0)) * CFrame.Angles(0, 0, math.rad(90))
	)
	ring.Shape = Enum.PartType.Cylinder
	ring.Transparency = 0.1
	TweenService:Create(ring, info, {
		Transparency = 1,
		Size = Vector3.new(0.2, CFG.RingEndDiameter, CFG.RingEndDiameter),
	}):Play()

	local light = Instance.new("PointLight")
	light.Color = CFG.BeamColor
	light.Range = 18
	light.Brightness = 3
	light.Parent = beam
	TweenService:Create(light, info, { Brightness = 0 }):Play()

	task.delay(seconds + 0.1, function()
		beam:Destroy()
		ring:Destroy()
	end)

	if CFG.SoundId ~= "" then
		local sound = Instance.new("Sound")
		sound.SoundId = CFG.SoundId
		sound.Volume = CFG.SoundVolume
		sound.Parent = root
		sound.Ended:Once(function()
			sound:Destroy()
		end)
		sound:Play()
	end
end

local function showBanner(newLevel: number, levelsGained: number)
	local now = os.clock()
	if banner.Visible and now - bannerShownAt <= CFG.AggregateWindow + CFG.BannerSeconds then
		bannerLevels += levelsGained -- merge into the open banner
	else
		bannerLevels = levelsGained
	end
	bannerShownAt = now
	bannerToken += 1
	local token = bannerToken

	titleLabel.Text = "LEVEL UP"
	local reached = string.format("Level %d", newLevel)
	if bannerLevels > 1 then
		reached ..= string.format("  (+%d levels)", bannerLevels)
	end
	detailLabel.Text = string.format(
		"%s\n+%d attribute points  ·  +%d skill point%s",
		reached,
		bannerLevels * ExperienceConfig.AttributePointsPerLevel,
		bannerLevels * ExperienceConfig.SkillPointsPerLevel,
		if bannerLevels * ExperienceConfig.SkillPointsPerLevel == 1 then "" else "s"
	)
	titleLabel.TextTransparency = 0
	detailLabel.TextTransparency = 0
	banner.Visible = true
	bannerScale.Scale = 0.85
	TweenService:Create(bannerScale, TweenInfo.new(0.25, Enum.EasingStyle.Back), { Scale = 1 }):Play()

	task.delay(CFG.BannerSeconds, function()
		if token ~= bannerToken then
			return
		end
		local fade = TweenInfo.new(0.5)
		TweenService:Create(titleLabel, fade, { TextTransparency = 1 }):Play()
		TweenService:Create(detailLabel, fade, { TextTransparency = 1 }):Play()
		task.delay(0.5, function()
			if token == bannerToken then
				banner.Visible = false
				bannerLevels = 0
			end
		end)
	end)
end

local function build(): ScreenGui
	bannerScale = Instance.new("UIScale")
	titleLabel = Instance.new("TextLabel")
	titleLabel.Name = "Title"
	titleLabel.BackgroundTransparency = 1
	titleLabel.Size = UDim2.new(1, 0, 0, 64)
	titleLabel.FontFace = F.Title
	titleLabel.TextSize = 56
	titleLabel.TextColor3 = C.Gold
	titleLabel.TextStrokeTransparency = 0.35
	titleLabel.Text = ""
	detailLabel = Instance.new("TextLabel")
	detailLabel.Name = "Detail"
	detailLabel.BackgroundTransparency = 1
	detailLabel.Position = UDim2.fromOffset(0, 66)
	detailLabel.Size = UDim2.new(1, 0, 0, 50)
	detailLabel.FontFace = F.Numbers
	detailLabel.TextSize = 20
	detailLabel.TextColor3 = C.Text
	detailLabel.TextStrokeTransparency = 0.5
	detailLabel.Text = ""

	banner = Instance.new("Frame")
	banner.Name = "Banner"
	banner.AnchorPoint = Vector2.new(0.5, 0.5)
	banner.Position = UDim2.fromScale(0.5, 0.24)
	banner.Size = UDim2.fromOffset(640, 120)
	banner.BackgroundTransparency = 1
	banner.Visible = false
	bannerScale.Parent = banner
	titleLabel.Parent = banner
	detailLabel.Parent = banner

	local gui = Instance.new("ScreenGui")
	gui.Name = GUI_NAME
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 12
	banner.Parent = gui
	return gui
end

function LevelUpController.Start()
	local playerGui = player:WaitForChild("PlayerGui")
	local existing = playerGui:FindFirstChild(GUI_NAME)
	if existing then
		existing:Destroy()
	end
	build().Parent = playerGui

	effectsFolder = Instance.new("Folder")
	effectsFolder.Name = "LevelUpEffects"
	effectsFolder.Parent = workspace

	Net.event("LevelUp").OnClientEvent:Connect(function(userId: number, newLevel: number, levelsGained: number)
		if type(newLevel) ~= "number" or type(levelsGained) ~= "number" then
			return
		end
		local source = Players:GetPlayerByUserId(userId)
		if source and source.Character then
			playEffect(source.Character)
		end
		if source == player then
			showBanner(newLevel, levelsGained)
		end
	end)
end

return LevelUpController
