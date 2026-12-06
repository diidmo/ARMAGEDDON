--!strict
--[[
	MovementController
	Screen-relative WASD movement for the fixed isometric camera.
	- Replaces Roblox's default keyboard controls (which are camera-relative and allow jumping).
	- W always moves "up" on screen; diagonals are normalized (not faster).
	- Movement only: aiming is independent (AimController). Facing while casting is handled by
	  SkillController (it turns Humanoid.AutoRotate off while casting).
	- Re-applies character setup on every spawn.
	- Key state comes from InputController, which ignores keys typed in chat/text boxes
	  (M2 chat fix) and prevents stuck keys.

	Note: WalkSpeed is applied on the client. Since M7 the server validates movement with a
	tolerant budget (MovementService); comprehensive anti-cheat is M10.
	GetMoveDirection() (M7) gives the current normalized world direction for the dodge.
	P2.2: WalkSpeed = Config/Movement.WalkSpeed × the server-published MovementSpeedMultiplier
	(equipment). The client only applies the value; the server validates with its own copy.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CameraConfig = require(ReplicatedStorage.Shared.Config.Camera)
local MovementConfig = require(ReplicatedStorage.Shared.Config.Movement)
local PlayerAttributes = require(ReplicatedStorage.Shared.PlayerAttributes)
local IsoMath = require(ReplicatedStorage.Shared.Util.IsoMath)
local InputController = require(script.Parent.InputController)

local RENDER_STEP_NAME = "ArmageddonMovement"
local RENDER_PRIORITY = Enum.RenderPriority.Input.Value + 1

local MovementController = {}

local player = Players.LocalPlayer
local humanoid: Humanoid? = nil
local defaultControls: any = nil
local moveX, moveZ = 0, 0 -- last world move direction (unit or zero)

local function disableDefaultControls()
	if not defaultControls then
		local playerScripts = player:WaitForChild("PlayerScripts")
		local playerModule = playerScripts:WaitForChild("PlayerModule") :: ModuleScript
		defaultControls = (require(playerModule) :: any):GetControls()
	end
	defaultControls:Disable()
end

local SPEED_ATTRIBUTE = PlayerAttributes.Stats.movementSpeedMultiplier

-- Base walk speed × the server-resolved equipment multiplier (1 when not published yet).
local function walkSpeed(): number
	local multiplier = player:GetAttribute(SPEED_ATTRIBUTE)
	if type(multiplier) ~= "number" or multiplier ~= multiplier or multiplier <= 0 then
		multiplier = 1
	end
	return MovementConfig.WalkSpeed * multiplier
end

local function setupCharacter(character: Model)
	local found = character:WaitForChild("Humanoid", 10)
	if not found or not found:IsA("Humanoid") then
		warn("[MovementController] Character has no Humanoid")
		return
	end
	if player.Character ~= character then
		return -- a newer character spawned while we were waiting
	end

	found.WalkSpeed = walkSpeed()
	if not MovementConfig.JumpEnabled then
		found.UseJumpPower = true
		found.JumpPower = 0
		found:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)
	end

	humanoid = found
	-- Default controls can re-enable themselves when a character spawns.
	disableDefaultControls()
end

local function isAnyKeyHeld(keys: { Enum.KeyCode }): boolean
	for _, key in keys do
		if InputController.IsKeyHeld(key) then
			return true
		end
	end
	return false
end

local function onRenderStep()
	local current = humanoid
	if not current or current.Parent ~= player.Character or current.Health <= 0 then
		return
	end

	local right, up = 0, 0
	local keys = MovementConfig.Keys
	if isAnyKeyHeld(keys.Up) then
		up += 1
	end
	if isAnyKeyHeld(keys.Down) then
		up -= 1
	end
	if isAnyKeyHeld(keys.Right) then
		right += 1
	end
	if isAnyKeyHeld(keys.Left) then
		right -= 1
	end

	local x, z = IsoMath.screenMoveToWorld(right, up, CameraConfig.Yaw)
	moveX, moveZ = x, z
	current:Move(Vector3.new(x, 0, z), false)
end

-- Current screen-relative WASD direction in world space (normalized), or (0, 0) if none.
function MovementController.GetMoveDirection(): (number, number)
	return moveX, moveZ
end

function MovementController.Start()
	player.CharacterAdded:Connect(setupCharacter)
	if player.Character then
		task.spawn(setupCharacter, player.Character)
	end
	RunService:BindToRenderStep(RENDER_STEP_NAME, RENDER_PRIORITY, onRenderStep)
	player:GetAttributeChangedSignal(SPEED_ATTRIBUTE):Connect(function()
		local current = humanoid
		if current and current.Parent == player.Character then
			current.WalkSpeed = walkSpeed()
		end
	end)
end

return MovementController
