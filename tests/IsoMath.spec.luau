--!strict
local IsoMath = require("../src/shared/Util/IsoMath")

local function near(a: number, b: number, tolerance: number?): boolean
	return math.abs(a - b) <= (tolerance or 1e-6)
end

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue

	t:test("clamp", function()
		expectEqual(IsoMath.clamp(5, 0, 10), 5)
		expectEqual(IsoMath.clamp(-1, 0, 10), 0)
		expectEqual(IsoMath.clamp(11, 0, 10), 10)
	end)

	t:test("dampAlpha: zero sharpness is instant, otherwise between 0 and 1", function()
		expectEqual(IsoMath.dampAlpha(0, 1 / 60), 1)
		local a = IsoMath.dampAlpha(25, 1 / 60)
		expectTrue(a > 0 and a < 1)
		expectEqual(IsoMath.dampAlpha(25, 0), 0)
	end)

	t:test("dampAlpha is frame-rate independent", function()
		-- Two 30 Hz steps must equal one 15 Hz step.
		local a30 = IsoMath.dampAlpha(10, 1 / 30)
		local remainingAfterTwo = (1 - a30) * (1 - a30)
		local a15 = IsoMath.dampAlpha(10, 2 / 30)
		expectTrue(near(1 - remainingAfterTwo, a15))
	end)

	t:test("cameraOffset has the configured distance and pitch", function()
		local x, y, z = IsoMath.cameraOffset(55, 45, 70)
		expectTrue(near(math.sqrt(x * x + y * y + z * z), 70), "distance")
		expectTrue(near(math.deg(math.asin(y / 70)), 55), "pitch")
		expectTrue(near(x, z), "yaw 45 puts camera on the diagonal")
		expectTrue(x > 0 and z > 0)
	end)

	t:test("screenMoveToWorld: up moves away from the camera", function()
		-- Camera offset direction (horizontal) is (sin yaw, cos yaw); up must be the opposite.
		for _, yaw in { 0, 45, 90, 200 } do
			local mx, mz = IsoMath.screenMoveToWorld(0, 1, yaw)
			local cx, _, cz = IsoMath.cameraOffset(55, yaw, 1)
			local length = math.sqrt(cx * cx + cz * cz)
			expectTrue(near(mx, -cx / length) and near(mz, -cz / length), "yaw " .. yaw)
		end
	end)

	t:test("screenMoveToWorld: right is perpendicular to up and screen-right", function()
		local ux, uz = IsoMath.screenMoveToWorld(0, 1, 0)
		local rx, rz = IsoMath.screenMoveToWorld(1, 0, 0)
		expectTrue(near(ux * rx + uz * rz, 0), "perpendicular")
		-- yaw 0: camera looks toward -Z, so screen-right is +X.
		expectTrue(near(rx, 1) and near(rz, 0))
	end)

	t:test("screenMoveToWorld: diagonals are normalized, no input is zero", function()
		local x, z = IsoMath.screenMoveToWorld(1, 1, 45)
		expectTrue(near(math.sqrt(x * x + z * z), 1))
		local zx, zz = IsoMath.screenMoveToWorld(0, 0, 45)
		expectEqual(zx, 0)
		expectEqual(zz, 0)
		local cx, cz = IsoMath.screenMoveToWorld(1, -1, 45) -- opposing keys cancel cleanly
		expectTrue(near(math.sqrt(cx * cx + cz * cz), 1))
	end)

	t:test("rayPlaneY hits the ground plane", function()
		local x, z = IsoMath.rayPlaneY(0, 10, 0, 1, -1, 0, 0)
		expectTrue(x ~= nil and z ~= nil)
		expectTrue(near(x :: number, 10) and near(z :: number, 0))
	end)

	t:test("rayPlaneY returns nil for rays that never reach the plane", function()
		local x1 = IsoMath.rayPlaneY(0, 10, 0, 1, 0, 0, 0) -- parallel
		local x2 = IsoMath.rayPlaneY(0, 10, 0, 0, 1, 0, 0) -- pointing up
		local x3 = IsoMath.rayPlaneY(0, -5, 0, 0, -1, 0, 0) -- plane is behind the ray
		expectEqual(x1, nil)
		expectEqual(x2, nil)
		expectEqual(x3, nil)
	end)

	t:test("validateCameraConfig accepts sane values and rejects bad ones", function()
		local base = {
			Pitch = 55,
			Yaw = 45,
			FieldOfView = 40,
			DefaultDistance = 70,
			MinDistance = 40,
			MaxDistance = 110,
			ZoomStep = 8,
			FollowSharpness = 25,
			ZoomSharpness = 14,
			FocusHeightOffset = 2,
			SnapDistance = 60,
		}
		expectTrue((IsoMath.validateCameraConfig(base)))

		local function with(key: string, value: number)
			local copy = table.clone(base) :: any
			copy[key] = value
			return copy
		end
		expectEqual((IsoMath.validateCameraConfig(with("Pitch", 95))), false)
		expectEqual((IsoMath.validateCameraConfig(with("DefaultDistance", 200))), false)
		expectEqual((IsoMath.validateCameraConfig(with("MinDistance", 500))), false)
		expectEqual((IsoMath.validateCameraConfig(with("FollowSharpness", -1))), false)
	end)
end
