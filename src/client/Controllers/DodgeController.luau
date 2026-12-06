--!strict
--[[
	DodgeController – Space dash (M7), client side.

	- One dodge per Space PRESS (InputController.OnKeyPressed: holding never repeats; ignored
	  while typing or when UI captured the key). Dead players cannot dodge.
	- Direction: current screen-relative WASD direction (MovementController, normalized), or the
	  character's facing when no key is held. The mouse is not used.
	- Prediction: the dash starts immediately. The path is computed like the server does
	  (DodgeMath.dashEnd arena clamp + Spherecast against solid world geometry, enemies and
	  characters ignored) and the HumanoidRootPart is moved along it for the resolved duration.
	- Reconciliation: DodgeResult(seq, ok, travel). Rejected -> the dash stops at once and the
	  cooldown display returns to the server's values (the server corrects the position if
	  needed). Accepted with a shorter server path -> the local dash is shortened to match.
	- Cooldown/charges for the HUD come from server attributes (DodgeReadyAt, DodgeCharges),
	  predicted locally between press and answer.
	- Visuals: white-gold trail, translucent afterimage, golden particle burst; other players'
	  dashes are shown from DodgePerformed. No screen shake. No invulnerability.
	- M9: a streak of 1–3 afterimages along the dash (visual quality preset), pooled dust
	  bursts at the start and end (VfxController), trail length from the preset, Dodge sound.
	  Dodge rules are unchanged.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.Arena)
local DodgeConfig = require(ReplicatedStorage.Shared.Config.Dodge)
local Net = require(ReplicatedStorage.Shared.Net)
local PlayerAttributes = require(ReplicatedStorage.Shared.PlayerAttributes)
local DodgeMath = require(ReplicatedStorage.Shared.Util.DodgeMath)
local HUDController = require(script.Parent.HUDController)
local InputController = require(script.Parent.InputController)
local MovementController = require(script.Parent.MovementController)
local AudioController = require(script.Parent.AudioController)
local SettingsController = require(script.Parent.SettingsController)
local VfxController = require(script.Parent.VfxController)

local RENDER_STEP_NAME = "ArmageddonDodge"
local RENDER_PRIORITY = Enum.RenderPriority.Input.Value + 2 -- after MovementController
local DODGE_KEY = Enum.KeyCode.Space
local EFFECT_FOLDER = "DodgeEffects"
local TRAIL_COLOR = Color3.fromRGB(255, 246, 220)
local GOLD = Color3.fromRGB(240, 196, 92)
local NON_BLOCKING = { "ClientEnemies", "ClientEffects", "CombatTargets", "LevelUpEffects", EFFECT_FOLDER }

type Dash = {
	seq: number,
	start: Vector3,
	dirX: number,
	dirZ: number,
	travel: number,
	duration: number,
	startedAt: number,
}

local DodgeController = {}

local player = Players.LocalPlayer
local resolved = DodgeMath.resolve(DodgeConfig, nil)
local requestRemote: RemoteEvent
local seq = 0
local dash: Dash? = nil
-- Predicted charges in SERVER time (same DodgeMath rules as the server).
local charges: DodgeMath.ChargeState = DodgeMath.newCharges(resolved)
local effectsFolder: Folder
local castParams = RaycastParams.new()
castParams.FilterType = Enum.RaycastFilterType.Exclude
castParams.RespectCanCollide = true

local function getRoot(character: Model?): BasePart?
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function isAlive(): boolean
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return player:GetAttribute(PlayerAttributes.Alive) == true and humanoid ~= nil and humanoid.Health > 0
end

local function refreshCastFilter()
	local ignore: { Instance } = {}
	for _, other in Players:GetPlayers() do
		if other.Character then
			table.insert(ignore, other.Character)
		end
	end
	for _, name in NON_BLOCKING do
		local folder = workspace:FindFirstChild(name)
		if folder then
			table.insert(ignore, folder)
		end
	end
	castParams.FilterDescendantsInstances = ignore
end

-- Same rule as MovementService.ComputeDashEnd: arena clamp, then sphere sweep. Returns travel.
local function computeTravel(start: Vector3, dirX: number, dirZ: number): number
	local half = ArenaConfig.Size / 2 - ArenaConfig.WalkableInset
	local _, _, travel = DodgeMath.dashEnd(start.X, start.Z, dirX, dirZ, resolved.distance, half)
	if travel <= 0 then
		return 0
	end
	refreshCastFilter()
	local hit =
		workspace:Spherecast(start, DodgeConfig.CollisionRadius, Vector3.new(dirX, 0, dirZ) * travel, castParams)
	if hit then
		travel = math.max(0, hit.Distance - DodgeConfig.WallMargin)
	end
	return travel
end

-- Visuals --------------------------------------------------------------------------------------

local function particleBurst(position: Vector3)
	VfxController.Emit("DodgeDust", position - Vector3.new(0, 2, 0))
end

-- Translucent white-gold copy of the character's visible parts at its current pose.
local function afterimage(character: Model)
	local copies: { BasePart } = {}
	for _, item in character:GetDescendants() do
		if item:IsA("BasePart") and item.Name ~= "HumanoidRootPart" and item.Transparency < 1 then
			local copy = item:Clone()
			for _, child in copy:GetChildren() do
				if not child:IsA("DataModelMesh") then
					child:Destroy()
				end
			end
			copy.Anchored = true
			copy.CanCollide = false
			copy.CanQuery = false
			copy.CanTouch = false
			copy.CastShadow = false
			copy.Material = Enum.Material.Neon
			copy.Color = TRAIL_COLOR
			copy.Transparency = 0.55
			if copy:IsA("MeshPart") then
				copy.TextureID = ""
			end
			copy.Parent = effectsFolder
			table.insert(copies, copy)
		end
	end
	local info = TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	for _, copy in copies do
		TweenService:Create(copy, info, { Transparency = 1 }):Play()
	end
	task.delay(0.4, function()
		for _, copy in copies do
			copy:Destroy()
		end
	end)
end

local function attachTrail(root: BasePart, seconds: number)
	local top = Instance.new("Attachment")
	top.Position = Vector3.new(0, 1, 0)
	top.Parent = root
	local bottom = Instance.new("Attachment")
	bottom.Position = Vector3.new(0, -1.4, 0)
	bottom.Parent = root
	local trail = Instance.new("Trail")
	trail.Attachment0 = top
	trail.Attachment1 = bottom
	trail.Lifetime = 0.22 * math.max(0.5, SettingsController.GetPreset().trailLength)
	trail.LightEmission = 1
	trail.FaceCamera = true
	trail.Color = ColorSequence.new(TRAIL_COLOR, GOLD)
	trail.Transparency = NumberSequence.new(0.2, 1)
	trail.Parent = root
	task.delay(seconds, function()
		trail.Enabled = false
		task.delay(0.3, function()
			trail:Destroy()
			top:Destroy()
			bottom:Destroy()
		end)
	end)
end

-- Afterimages: the first at the start, the rest spread along the dash (quality preset count).
local function afterimageStreak(character: Model, duration: number)
	afterimage(character)
	local count = math.max(1, SettingsController.GetPreset().afterimages)
	for i = 2, count do
		task.delay(duration * (i - 1) / count, function()
			if character.Parent then
				afterimage(character)
			end
		end)
	end
end

local function playVisuals(character: Model, root: BasePart, duration: number)
	afterimageStreak(character, duration)
	particleBurst(root.Position)
	attachTrail(root, duration + 0.05)
	AudioController.Play("Dodge", root.Position)
	task.delay(duration, function()
		if root.Parent then
			particleBurst(root.Position)
		end
	end)
end

-- Dash movement --------------------------------------------------------------------------------

local function stopDash()
	local current = dash
	dash = nil
	if not current then
		return
	end
	local root = getRoot(player.Character)
	if root then
		local velocity = root.AssemblyLinearVelocity
		root.AssemblyLinearVelocity = Vector3.new(0, velocity.Y, 0)
	end
end

local function onRenderStep()
	local current = dash
	if not current then
		return
	end
	local root = getRoot(player.Character)
	if not root or not isAlive() then
		dash = nil
		return
	end
	local alpha = math.clamp((os.clock() - current.startedAt) / current.duration, 0, 1)
	local distance = current.travel * alpha
	local position = Vector3.new(
		current.start.X + current.dirX * distance,
		root.Position.Y,
		current.start.Z + current.dirZ * distance
	)
	local direction = Vector3.new(current.dirX, 0, current.dirZ)
	root.CFrame = CFrame.lookAt(position, position + direction)
	local speed = current.travel / current.duration
	root.AssemblyLinearVelocity = Vector3.new(current.dirX * speed, root.AssemblyLinearVelocity.Y, current.dirZ * speed)
	if alpha >= 1 then
		stopDash()
	end
end

local function tryDodge()
	if dash or not isAlive() then
		return
	end
	local character = player.Character
	local root = getRoot(character)
	if not character or not root then
		return
	end
	local now = workspace:GetServerTimeNow()
	if not DodgeMath.tryConsume(charges, now, resolved, 0) then
		return -- on cooldown: nothing happens (a new press is needed later)
	end

	local dirX, dirZ = MovementController.GetMoveDirection()
	local ok, unitX, unitZ = DodgeMath.normalizeDirection(dirX, dirZ)
	if not ok then
		local look = root.CFrame.LookVector
		ok, unitX, unitZ = DodgeMath.normalizeDirection(look.X, look.Z)
		if not ok then
			unitX, unitZ = 0, -1
		end
	end

	seq += 1
	requestRemote:FireServer(seq, unitX, unitZ)
	local start = root.Position
	dash = {
		seq = seq,
		start = start,
		dirX = unitX,
		dirZ = unitZ,
		travel = computeTravel(start, unitX, unitZ),
		duration = resolved.duration,
		startedAt = os.clock(),
	}
	playVisuals(character, root, resolved.duration)
end

local function syncFromAttributes()
	local readyAt = player:GetAttribute(PlayerAttributes.DodgeReadyAt)
	local count = player:GetAttribute(PlayerAttributes.DodgeCharges)
	charges.charges = if type(count) == "number" then count else resolved.maxCharges
	charges.nextChargeAt = if type(readyAt) == "number" then readyAt else 0
end

local function onDodgeResult(resultSeq: number, ok: boolean, payload: any)
	local current = dash
	if not ok then
		if current and current.seq == resultSeq then
			stopDash()
		end
		syncFromAttributes()
		if payload == "Cooldown" then
			HUDController.ShowMessage("Dodge not ready")
		end
		return
	end
	-- Server path shorter (e.g. it saw a wall closer): shorten the local dash to match.
	if current and current.seq == resultSeq and type(payload) == "number" and payload < current.travel - 2 then
		current.travel = math.max(0, payload)
	end
end

local function onDodgePerformed(userId: number, start: Vector3, _finish: Vector3, duration: number)
	if userId == player.UserId then
		return -- own visuals were played at the press
	end
	local other = Players:GetPlayerByUserId(userId)
	local character = other and other.Character
	local root = getRoot(character)
	if character and root and typeof(start) == "Vector3" then
		local seconds = if type(duration) == "number" then duration else 0.15
		afterimageStreak(character, seconds)
		particleBurst(start)
		attachTrail(root, seconds + 0.1)
	end
end

local function updateHud()
	local now = workspace:GetServerTimeNow()
	local remaining = math.max(0, DodgeMath.readyAt(charges, now, resolved) - now)
	HUDController.SetDodgeState(remaining / resolved.cooldown, remaining, charges.charges, resolved.maxCharges)
end

function DodgeController.Start()
	local existing = workspace:FindFirstChild(EFFECT_FOLDER)
	if existing then
		existing:Destroy()
	end
	effectsFolder = Instance.new("Folder")
	effectsFolder.Name = EFFECT_FOLDER
	effectsFolder.Parent = workspace

	requestRemote = Net.event("DodgeRequest")
	Net.event("DodgeResult").OnClientEvent:Connect(onDodgeResult)
	Net.event("DodgePerformed").OnClientEvent:Connect(onDodgePerformed)
	player:GetAttributeChangedSignal(PlayerAttributes.DodgeReadyAt):Connect(syncFromAttributes)
	player:GetAttributeChangedSignal(PlayerAttributes.DodgeCharges):Connect(syncFromAttributes)
	syncFromAttributes()

	HUDController.SetDodgeTooltip(
		"Dodge",
		string.format(
			"Key: Space\nDash %d studs in your movement direction\n(facing direction when standing still)\nCooldown: %g s · Mana cost: 0\nNo invulnerability – attacks can still hit you",
			resolved.distance,
			resolved.cooldown
		)
	)
	InputController.OnKeyPressed(DODGE_KEY, tryDodge)
	player.CharacterAdded:Connect(function()
		dash = nil
	end)
	RunService:BindToRenderStep(RENDER_STEP_NAME, RENDER_PRIORITY, onRenderStep)
	RunService.RenderStepped:Connect(updateHud)
end

return DodgeController
