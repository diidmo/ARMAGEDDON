--!strict
-- P2.1: UI control helpers (sliders, number inputs, scaling).
local UIMath = require("../src/shared/Util/UIMath")
local Settings = require("../src/shared/Config/Settings")

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue

	t:test("slider mapping snaps to the step grid and clamps", function()
		expectEqual(UIMath.fractionToValue(0, 0, 100, 1), 0)
		expectEqual(UIMath.fractionToValue(1, 0, 100, 1), 100)
		expectEqual(UIMath.fractionToValue(0.333, 0, 100, 5), 35)
		expectEqual(UIMath.fractionToValue(-2, 0, 100, 1), 0)
		expectEqual(UIMath.fractionToValue(9, 0, 100, 1), 100)
		expectEqual(UIMath.valueToFraction(50, 0, 100), 0.5)
		expectEqual(UIMath.valueToFraction(5, 10, 10), 0)
		expectEqual(UIMath.snap(0.37, 0, 1, 0.1), 0.4)
	end)

	t:test("number input parsing", function()
		expectEqual(UIMath.parseWhole("60", 1, 255), 60)
		expectEqual(UIMath.parseWhole(" 80% ", 0, 100), 80)
		expectEqual(UIMath.parseWhole("999", 1, 255), 255)
		expectEqual(UIMath.parseWhole("-4", 1, 255), 1)
		expectEqual(UIMath.parseWhole("abc", 1, 255), nil)
		expectEqual(UIMath.parseWhole("", 1, 255), nil)
		expectEqual(UIMath.parseWhole("nan", 1, 255), nil)
		expectEqual(UIMath.parseWhole("inf", 1, 255), nil)
	end)

	t:test("percent text and screen scale", function()
		expectEqual(UIMath.percentText(79.6), "80%")
		expectEqual(UIMath.screenScale(1080, 1080, 0.7, 1.25), 1)
		expectEqual(UIMath.screenScale(540, 1080, 0.7, 1.25), 0.7)
		expectEqual(UIMath.screenScale(2160, 1080, 0.7, 1.25), 1.25)
		expectEqual(UIMath.screenScale(0, 1080, 0.7, 1.25), 1)
	end)

	t:test("settings defaults: only functional settings, valid ranges", function()
		for _, category in Settings.Categories do
			expectTrue(type(category) == "string")
		end
		expectEqual(#Settings.Categories, 5)
		expectTrue(Settings.Defaults.DamageNumbers == true)
		local camera = Settings.CameraDistance
		expectTrue(camera.Min < camera.Max and camera.Step > 0)
		for _, key in Settings.Toggles do
			expectEqual(type(Settings.Defaults[key]), "boolean", key)
		end
	end)
end
