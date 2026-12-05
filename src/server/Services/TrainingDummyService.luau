--!strict
--[[
	TrainingDummyService – STUDIO ONLY stationary combat targets.

	Registers each dummy through TargetRegistry (same interface future enemies use), so
	projectiles do not know dummies exist. Large health pool, server-side health display,
	automatic reset when defeated, and ResetAll() for the dev panel.
	Never awards XP, loot or currency. Does nothing in published games.
	M4: not spawned automatically unless Config Debug.TrainingDummies.AutoSpawn is true;
	the dev panel button "Spawn Dummies" calls SpawnAll().
]]

local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DebugConfig = require(ReplicatedStorage.Shared.Config.Debug)
local TargetRegistry = require(script.Parent.Parent.Combat.TargetRegistry)

local FOLDER_NAME = "CombatTargets"

type Dummy = {
	target: TargetRegistry.Target,
	health: number,
	alive: boolean,
	model: Model,
	fill: Frame,
	text: TextLabel,
}

local TrainingDummyService = {}

local dummies: { Dummy } = {}

local function findGroundY(x: number, z: number, ignore: { Instance }): number
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	local result = workspace:Raycast(Vector3.new(x, 500, z), Vector3.new(0, -1000, 0), params)
	return if result then result.Position.Y else 0
end

local function updateDisplay(dummy: Dummy)
	local maxHealth = DebugConfig.TrainingDummies.MaxHealth
	dummy.fill.Size = UDim2.fromScale(math.clamp(dummy.health / maxHealth, 0, 1), 1)
	dummy.text.Text = if dummy.alive
		then string.format("%d / %d", math.ceil(dummy.health), maxHealth)
		else "DEFEATED – resetting"
end

local function reset(dummy: Dummy)
	dummy.health = DebugConfig.TrainingDummies.MaxHealth
	dummy.alive = true
	updateDisplay(dummy)
end

local function buildModel(name: string, groundPosition: Vector3, folder: Instance): (Model, Frame, TextLabel)
	local settings = DebugConfig.TrainingDummies
	local model = Instance.new("Model")
	model.Name = name

	local base = Instance.new("Part")
	base.Name = "Base"
	base.Shape = Enum.PartType.Cylinder
	base.Size = Vector3.new(0.6, settings.Radius * 2 + 1.2, settings.Radius * 2 + 1.2)
	base.CFrame = CFrame.new(groundPosition + Vector3.new(0, 0.3, 0)) * CFrame.Angles(0, 0, math.rad(90))
	base.Color = Color3.fromRGB(45, 42, 46)
	base.Material = Enum.Material.Slate
	base.Anchored = true
	base.Parent = model

	local body = Instance.new("Part")
	body.Name = "Body"
	body.Shape = Enum.PartType.Cylinder
	body.Size = Vector3.new(settings.Height, settings.Radius * 2, settings.Radius * 2)
	body.CFrame = CFrame.new(groundPosition + Vector3.new(0, settings.Height / 2, 0))
		* CFrame.Angles(0, 0, math.rad(90))
	body.Color = Color3.fromRGB(110, 28, 32)
	body.Material = Enum.Material.Fabric
	body.Anchored = true
	body.Parent = model
	model.PrimaryPart = body

	local gui = Instance.new("BillboardGui")
	gui.Name = "HealthDisplay"
	gui.Size = UDim2.fromOffset(170, 44)
	gui.StudsOffsetWorldSpace = Vector3.new(0, settings.Height / 2 + 2, 0)
	gui.AlwaysOnTop = true
	gui.MaxDistance = 250
	gui.Parent = body

	local title = Instance.new("TextLabel")
	title.BackgroundTransparency = 1
	title.Size = UDim2.new(1, 0, 0, 18)
	title.Font = Enum.Font.BuilderSansBold
	title.TextSize = 15
	title.TextColor3 = Color3.fromRGB(212, 178, 108)
	title.TextStrokeTransparency = 0.4
	title.Text = name
	title.Parent = gui

	local bar = Instance.new("Frame")
	bar.Position = UDim2.fromOffset(0, 22)
	bar.Size = UDim2.new(1, 0, 0, 18)
	bar.BackgroundColor3 = Color3.fromRGB(28, 10, 12)
	bar.BorderSizePixel = 0
	bar.Parent = gui
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(138, 114, 72)
	stroke.Parent = bar

	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = Color3.fromRGB(196, 32, 40)
	fill.BorderSizePixel = 0
	fill.Parent = bar

	local text = Instance.new("TextLabel")
	text.BackgroundTransparency = 1
	text.Size = UDim2.fromScale(1, 1)
	text.Font = Enum.Font.BuilderSansBold
	text.TextSize = 14
	text.TextColor3 = Color3.new(1, 1, 1)
	text.TextStrokeTransparency = 0.3
	text.ZIndex = 2
	text.Parent = bar

	model.Parent = folder
	return model, fill, text
end

local function createDummy(name: string, x: number, z: number, folder: Instance)
	local settings = DebugConfig.TrainingDummies
	local groundY = findGroundY(x, z, { folder })
	local center = Vector3.new(x, groundY + settings.Height / 2, z)
	local model, fill, text = buildModel(name, Vector3.new(x, groundY, z), folder)

	local dummy: Dummy
	local target: TargetRegistry.Target = {
		id = TargetRegistry.allocateId(),
		faction = TargetRegistry.Factions.Enemies,
		radius = settings.Radius,
		height = settings.Height,
		getPosition = function()
			return center
		end,
		isAlive = function()
			return dummy.alive
		end,
		applyDamage = function(info)
			if not dummy.alive then
				return { applied = 0, killed = false }
			end
			local before = dummy.health
			dummy.health = math.max(0, before - info.amount)
			local killed = dummy.health <= 0
			if killed then
				dummy.alive = false
				task.delay(settings.ResetDelay, reset, dummy)
			end
			updateDisplay(dummy)
			return { applied = before - dummy.health, killed = killed }
		end,
	}
	dummy = { target = target, health = settings.MaxHealth, alive = true, model = model, fill = fill, text = text }
	model:SetAttribute("TargetId", target.id)
	TargetRegistry.register(target)
	updateDisplay(dummy)
	table.insert(dummies, dummy)
end

local function isAllowed(): boolean
	local settings = DebugConfig.TrainingDummies
	return settings.Enabled and (not settings.StudioOnly or RunService:IsStudio())
end

-- Spawns the dummies (dev panel "Spawn Dummies"). If they already exist, resets them instead.
function TrainingDummyService.SpawnAll()
	local settings = DebugConfig.TrainingDummies
	if not isAllowed() then
		return
	end
	if #dummies > 0 then
		TrainingDummyService.ResetAll()
		return
	end

	local folder = workspace:FindFirstChild(FOLDER_NAME)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = FOLDER_NAME
		folder.Parent = workspace
	end

	local direction = settings.Direction.Unit
	for _, distance in settings.Distances do
		local position = settings.Origin + direction * distance
		createDummy(string.format("Training Dummy (%d studs)", distance), position.X, position.Z, folder :: Instance)
	end
	print(string.format("[TrainingDummyService] Spawned %d Studio-only training dummies", #dummies))
end

function TrainingDummyService.Start()
	if DebugConfig.TrainingDummies.AutoSpawn then
		TrainingDummyService.SpawnAll()
	end
end

-- Restores every dummy to full health (dev panel).
function TrainingDummyService.ResetAll()
	for _, dummy in dummies do
		reset(dummy)
	end
end

return TrainingDummyService
