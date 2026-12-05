--!strict
-- Isometric camera settings [Preliminary]. Documented in docs/BALANCE.md.

local IsoMath = require(script.Parent.Parent.Util.IsoMath)

local Camera: IsoMath.CameraConfig = {
	-- Fixed angle
	Pitch = 55, -- degrees above the horizon (90 = top-down)
	Yaw = 45, -- degrees around the vertical axis
	FieldOfView = 40, -- vertical FOV; lower = flatter, more "isometric" look

	-- Zoom (mouse wheel), in studs from the focus point
	DefaultDistance = 70,
	MinDistance = 40,
	MaxDistance = 110,
	ZoomStep = 8, -- studs per wheel notch

	-- Smoothing (0 = instant). Higher = snappier.
	FollowSharpness = 25, -- steady-state lag ≈ walkSpeed / sharpness studs
	ZoomSharpness = 14,

	FocusHeightOffset = 2, -- studs above HumanoidRootPart the camera looks at
	SnapDistance = 60, -- jump instantly instead of gliding when the target moves this far (e.g. respawn)
}

return table.freeze(Camera)
