--!strict
--[[
	IsoMath
	Pure math for the isometric camera, screen-relative movement and ground aiming.
	Works on plain numbers (no Vector3) so it can be unit-tested with Lune.
	Angles are in degrees.
]]

local IsoMath = {}

local EPSILON = 1e-6

function IsoMath.clamp(value: number, min: number, max: number): number
	if value < min then
		return min
	elseif value > max then
		return max
	end
	return value
end

--[[
	Frame-rate independent smoothing factor for exponential damping:
	    current = current + (target - current) * dampAlpha(sharpness, dt)
	Higher sharpness = snappier. sharpness <= 0 means "no smoothing" (instant).
]]
function IsoMath.dampAlpha(sharpness: number, dt: number): number
	if sharpness <= 0 then
		return 1
	end
	return 1 - math.exp(-sharpness * math.max(dt, 0))
end

--[[
	Offset from the focus point to the camera position.
	pitch: angle above the horizon (90 = straight down). yaw: rotation around the vertical axis.
	yaw = 0 puts the camera on the +Z side looking toward -Z.
]]
function IsoMath.cameraOffset(pitch: number, yaw: number, distance: number): (number, number, number)
	local p = math.rad(pitch)
	local y = math.rad(yaw)
	local horizontal = math.cos(p) * distance
	return math.sin(y) * horizontal, math.sin(p) * distance, math.cos(y) * horizontal
end

--[[
	Converts screen-relative input (right: -1..1, up: -1..1) into a world-space XZ direction
	for a camera with the given yaw. "Up" on screen = away from the camera along the ground.
	The result is normalized, so diagonal movement is not faster. Returns (0, 0) for no input.
]]
function IsoMath.screenMoveToWorld(right: number, up: number, yaw: number): (number, number)
	local length = math.sqrt(right * right + up * up)
	if length < EPSILON then
		return 0, 0
	end
	right /= length
	up /= length

	local y = math.rad(yaw)
	-- Ground-projected camera forward and right vectors.
	local forwardX, forwardZ = -math.sin(y), -math.cos(y)
	local rightX, rightZ = math.cos(y), -math.sin(y)

	return forwardX * up + rightX * right, forwardZ * up + rightZ * right
end

--[[
	Intersects a ray with the horizontal plane Y = planeY.
	Returns the hit X and Z, or nil if the ray does not point down toward the plane.
]]
function IsoMath.rayPlaneY(
	originX: number,
	originY: number,
	originZ: number,
	directionX: number,
	directionY: number,
	directionZ: number,
	planeY: number
): (number?, number?)
	if directionY > -EPSILON then
		return nil, nil
	end
	local t = (planeY - originY) / directionY
	if t < 0 then
		return nil, nil
	end
	return originX + directionX * t, originZ + directionZ * t
end

export type CameraConfig = {
	Pitch: number,
	Yaw: number,
	FieldOfView: number,
	DefaultDistance: number,
	MinDistance: number,
	MaxDistance: number,
	ZoomStep: number,
	FollowSharpness: number,
	ZoomSharpness: number,
	FocusHeightOffset: number,
	SnapDistance: number,
}

-- Returns true, or false plus a reason. Used at startup so a bad config fails loudly.
function IsoMath.validateCameraConfig(config: CameraConfig): (boolean, string?)
	if config.Pitch < 10 or config.Pitch > 89 then
		return false, "Pitch must be between 10 and 89 degrees"
	end
	if config.FieldOfView < 1 or config.FieldOfView > 120 then
		return false, "FieldOfView must be between 1 and 120"
	end
	if config.MinDistance <= 0 or config.MinDistance > config.MaxDistance then
		return false, "MinDistance must be > 0 and <= MaxDistance"
	end
	if config.DefaultDistance < config.MinDistance or config.DefaultDistance > config.MaxDistance then
		return false, "DefaultDistance must be within MinDistance..MaxDistance"
	end
	if config.ZoomStep < 0 or config.FollowSharpness < 0 or config.ZoomSharpness < 0 then
		return false, "ZoomStep and sharpness values must be >= 0"
	end
	if config.SnapDistance <= 0 then
		return false, "SnapDistance must be > 0"
	end
	return true, nil
end

return IsoMath
