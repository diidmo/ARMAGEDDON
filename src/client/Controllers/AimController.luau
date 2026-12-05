--!strict
--[[
	AimController
	Mouse-based ground aiming. Every frame (after the camera has moved) it casts a ray from the
	cursor onto the horizontal plane at the character's feet. Hitting a plane instead of parts
	means the aim point never jumps when the cursor passes over enemies or props.

	GetAimPoint() is what skills will use from M3 onwards.
	Optional developer-only ground marker (Config.Debug.AimMarker).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local DebugConfig = require(ReplicatedStorage.Shared.Config.Debug)
local IsoMath = require(ReplicatedStorage.Shared.Util.IsoMath)

local RENDER_STEP_NAME = "ArmageddonAim"
-- After CameraController (Camera + 1), so the ray uses this frame's camera.
local RENDER_PRIORITY = Enum.RenderPriority.Camera.Value + 2
local R6_LEG_HEIGHT = 2

local AimController = {}

local player = Players.LocalPlayer
local aimPoint: Vector3? = nil
local marker: BasePart? = nil

local function createMarker(): BasePart
	local settings = DebugConfig.AimMarker
	local part = Instance.new("Part")
	part.Name = "DevAimMarker"
	part.Shape = Enum.PartType.Cylinder
	part.Size = Vector3.new(0.2, settings.Diameter, settings.Diameter)
	part.Material = Enum.Material.Neon
	part.Color = settings.Color
	part.Transparency = settings.Transparency
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Parent = workspace -- client-side only, never replicated
	return part
end

-- Height of the ground under the character, derived from the rig (no raycast needed).
local function getGroundY(root: BasePart, humanoid: Humanoid): number
	local legs = if humanoid.RigType == Enum.HumanoidRigType.R6 then R6_LEG_HEIGHT else 0
	return root.Position.Y - root.Size.Y / 2 - humanoid.HipHeight - legs
end

local function onRenderStep()
	local camera = workspace.CurrentCamera
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")

	local newAim: Vector3? = nil
	if camera and root and root:IsA("BasePart") and humanoid then
		local groundY = getGroundY(root, humanoid)
		local mouse = UserInputService:GetMouseLocation()
		-- GetMouseLocation and ViewportPointToRay both use viewport coordinates (GUI inset included).
		local ray = camera:ViewportPointToRay(mouse.X, mouse.Y)
		local x, z = IsoMath.rayPlaneY(
			ray.Origin.X,
			ray.Origin.Y,
			ray.Origin.Z,
			ray.Direction.X,
			ray.Direction.Y,
			ray.Direction.Z,
			groundY
		)
		if x and z then
			newAim = Vector3.new(x, groundY, z)
		end
	end
	aimPoint = newAim

	if marker then
		if newAim then
			-- Cylinder axis is X; rotate so the flat face points up. Lifted slightly to avoid z-fighting.
			marker.CFrame = CFrame.new(newAim + Vector3.new(0, 0.1, 0)) * CFrame.Angles(0, 0, math.rad(90))
			marker.Transparency = DebugConfig.AimMarker.Transparency
		else
			marker.Transparency = 1
		end
	end
end

function AimController.Start()
	local settings = DebugConfig.AimMarker
	if settings.Enabled and (not settings.StudioOnly or RunService:IsStudio()) then
		marker = createMarker()
	end
	RunService:BindToRenderStep(RENDER_STEP_NAME, RENDER_PRIORITY, onRenderStep)
end

-- Current world-space aim point on the ground plane, or nil if unavailable.
function AimController.GetAimPoint(): Vector3?
	return aimPoint
end

return AimController
