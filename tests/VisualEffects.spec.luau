--!strict
-- M9 cosmetic effect and quality configuration.
local Effects = require("../src/shared/Config/Effects")
local Quality = require("../src/shared/Config/Quality")
local VisualQuality = require("../src/shared/Util/VisualQuality")

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue

	local function validRGB(c: { number }): boolean
		if #c ~= 3 then
			return false
		end
		for _, v in c do
			if v < 0 or v > 255 or v ~= math.floor(v) then
				return false
			end
		end
		return true
	end

	t:test("quality config validates; Low < Medium < High", function()
		local ok, problem = VisualQuality.validate(Quality)
		expectTrue(ok, problem)
		local low, med, high = Quality.Presets.Low, Quality.Presets.Medium, Quality.Presets.High
		expectTrue(low.particles < med.particles and med.particles <= high.particles)
		expectTrue(low.maxDynamicLights < med.maxDynamicLights and med.maxDynamicLights < high.maxDynamicLights)
		expectTrue(low.afterimages <= med.afterimages and med.afterimages <= high.afterimages)
		expectTrue(low.environment < high.environment)
		expectEqual(Quality.Default, "High")
	end)

	t:test("validation catches broken presets", function()
		expectEqual((VisualQuality.validate({ Order = { "X" }, Default = "X", Presets = {} })), false)
		local bad = { Order = { "A" }, Default = "A", Presets = { A = table.clone(Quality.Presets.High) } }
		bad.Presets.A.particles = 2
		expectEqual((VisualQuality.validate(bad)), false)
		expectEqual((VisualQuality.validate(nil)), false)
	end)

	t:test("scaledCount: essential effects never drop to zero; decorative may", function()
		expectEqual(VisualQuality.scaledCount(10, 1), 10)
		expectEqual(VisualQuality.scaledCount(10, 0.35), 4)
		expectEqual(VisualQuality.scaledCount(1, 0.2), 0)
		expectEqual(VisualQuality.scaledCount(1, 0.2, true), 1)
		expectEqual(VisualQuality.scaledCount(0, 1, true), 0)
		expectEqual(VisualQuality.scaledCount(10, 0 / 0, true), 1)
		for _, name in Quality.Order do
			expectTrue(VisualQuality.scaledCount(14, Quality.Presets[name].particles, true) >= 1)
		end
	end)

	t:test("light allowance respects the cap", function()
		expectEqual(VisualQuality.lightAllowance(3, 4), 1)
		expectEqual(VisualQuality.lightAllowance(5, 4), 0)
		expectTrue(Effects.LightPoolSize >= Quality.Presets.High.maxDynamicLights)
	end)

	t:test("particle kinds are valid and use engine-bundled textures only", function()
		for name, kind in Effects.Particles do
			expectTrue(string.sub(kind.texture, 1, 30) == "rbxasset://textures/particles/", name .. " texture")
			expectTrue(validRGB(kind.colors[1]) and validRGB(kind.colors[2]), name .. " colours")
			expectTrue(kind.lifetime[1] > 0 and kind.lifetime[1] <= kind.lifetime[2], name .. " lifetime")
			expectTrue(kind.speed[1] >= 0 and kind.speed[1] <= kind.speed[2], name .. " speed")
			expectTrue(kind.count > 0 and kind.count <= 40, name .. " bounded count")
			expectTrue(kind.spread >= 0 and kind.spread <= 180, name .. " spread")
		end
		expectTrue(Effects.EmittersPerKind >= 1 and Effects.EmittersPerKind <= 6, "bounded emitter pool")
	end)

	t:test("colours, vortex and environment values are sane", function()
		for name, c in Effects.Colors do
			expectTrue(validRGB(c), name)
		end
		expectTrue(Effects.Vortex.radius > 0 and Effects.Vortex.swirlArms >= 1)
		expectTrue(Effects.Beam.lightBrightness > 0 and Effects.Beam.lightBrightness <= 6)
		expectTrue(Effects.Environment.UpdateHz > 0 and Effects.Environment.UpdateHz <= 60)
		expectTrue(Effects.Environment.LavaStreams >= 0 and Effects.Environment.Bubbles <= 30)
		expectTrue(Effects.Boss.deathEruptions <= 10, "boss death effect is bounded")
	end)
end
