--!strict
--[[
	CameraController
	Fixed-angle isometric camera (Hero Siege / Path of Exile style).
	- Scriptable camera: no right-click rotation, no default Roblox camera behaviour.
	- Follows the character with frame-rate independent smoothing, keeping it centred.
	- Mouse-wheel zoom within configured limits.
	- Reads the character every frame, so it keeps working after respawn.
	- P2.1: Settings → General sets the target distance (slider) and can disable wheel zoom.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local CameraConfig = require(ReplicatedStorage.Shared.Config.Camera)
local IsoMath = require(ReplicatedStorage.Shared.Util.IsoMath)
local InputController = require(script.Parent.InputController)
local SettingsController = require(script.Parent.SettingsController)

local RENDER_STEP_NAME = "ArmageddonCamera"
-- Run right after Roblox's default camera step so ours always wins.
local RENDER_PRIORITY = Enum.RenderPriority.Camera.Value + 1

local CameraController = {}

local player = Players.LocalPlayer
local focus: Vector3? = nil
local targetDistance = CameraConfig.DefaultDistance
local currentDistance = CameraConfig.DefaultDistance

local function getRootPart(): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root
	end
	return nil
end

local function onRenderStep(dt: number)
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end

	-- Re-applied every frame: Roblox may reset these on respawn or camera replacement.
	if camera.CameraType ~= Enum.CameraType.Scriptable then
		camera.CameraType = Enum.CameraType.Scriptable
	end
	if camera.FieldOfView ~= CameraConfig.FieldOfView then
		camera.FieldOfView = CameraConfig.FieldOfView
	end

	local current = focus
	local root = getRootPart()
	if root then
		local target = root.Position + Vector3.new(0, CameraConfig.FocusHeightOffset, 0)
		if current == nil or (target - current).Magnitude > CameraConfig.SnapDistance then
			current = target
		else
			current = current:Lerp(target, IsoMath.dampAlpha(CameraConfig.FollowSharpness, dt))
		end
		focus = current
	end
	if current == nil then
		return
	end

	currentDistance += (targetDistance - currentDistance) * IsoMath.dampAlpha(CameraConfig.ZoomSharpness, dt)

	local offsetX, offsetY, offsetZ = IsoMath.cameraOffset(CameraConfig.Pitch, CameraConfig.Yaw, currentDistance)
	camera.CFrame = CFrame.lookAt(current + Vector3.new(offsetX, offsetY, offsetZ), current)
	camera.Focus = CFrame.new(current)
end

local function onInputChanged(input: InputObject, gameProcessed: boolean)
	if gameProcessed or input.UserInputType ~= Enum.UserInputType.MouseWheel then
		return
	end
	if InputController.IsPointerBlocked() then
		return -- P2.2: scrolling over the inventory never zooms the camera
	end
	if SettingsController.Get("WheelZoom") == false then
		return
	end
	-- Wheel forward (positive Z) zooms in.
	targetDistance = IsoMath.clamp(
		targetDistance - input.Position.Z * CameraConfig.ZoomStep,
		CameraConfig.MinDistance,
		CameraConfig.MaxDistance
	)
end

function CameraController.Init()
	local ok, reason = IsoMath.validateCameraConfig(CameraConfig)
	assert(ok, "Invalid Config.Camera: " .. tostring(reason))
end

function CameraController.Start()
	SettingsController.OnChanged(function(kind, key)
		if kind == "Setting" and key == "CameraDistance" then
			targetDistance = IsoMath.clamp(
				SettingsController.Get("CameraDistance"),
				CameraConfig.MinDistance,
				CameraConfig.MaxDistance
			)
		end
	end)
	UserInputService.InputChanged:Connect(onInputChanged)
	RunService:BindToRenderStep(RENDER_STEP_NAME, RENDER_PRIORITY, onRenderStep)
end

function CameraController.GetZoomDistance(): number
	return currentDistance
end

return CameraController
