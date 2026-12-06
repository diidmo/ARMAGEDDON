--!strict
--[[
	VisualQuality – pure helpers for the cosmetic quality presets (M9). No Roblox APIs.
]]

local VisualQuality = {}

--[[
	Particle/count scaling: base × multiplier, rounded. `essential` effects never drop below 1
	(warnings stay visible); decorative ones may drop to 0.
]]
function VisualQuality.scaledCount(base: number, multiplier: number, essential: boolean?): number
	if base ~= base or multiplier ~= multiplier then
		return if essential then 1 else 0
	end
	local count = math.floor(math.max(0, base) * math.clamp(multiplier, 0, 4) + 0.5)
	if essential and base > 0 then
		return math.max(1, count)
	end
	return count
end

-- Number of short-lived lights that may be added now (cap - currently alive, never negative).
function VisualQuality.lightAllowance(alive: number, cap: number): number
	return math.max(0, cap - alive)
end

local REQUIRED = {
	particles = "number",
	trails = "boolean",
	trailLength = "number",
	afterimages = "number",
	projectileLights = "boolean",
	maxDynamicLights = "number",
	environment = "number",
	ambientParticles = "boolean",
	damageNumberScale = "number",
}

-- Returns (ok, problem) for a quality config table { Order, Default, Presets }.
function VisualQuality.validate(config: any): (boolean, string?)
	if type(config) ~= "table" or type(config.Presets) ~= "table" or type(config.Order) ~= "table" then
		return false, "missing Presets/Order"
	end
	if not config.Presets[config.Default] then
		return false, "Default preset missing"
	end
	for _, name in config.Order do
		local preset = config.Presets[name]
		if not preset then
			return false, "preset " .. tostring(name) .. " missing"
		end
		for field, kind in REQUIRED do
			if type(preset[field]) ~= kind then
				return false, name .. "." .. field .. " must be a " .. kind
			end
		end
		if preset.particles < 0 or preset.particles > 1 or preset.environment < 0 or preset.environment > 1 then
			return false, name .. ": particles/environment must be 0..1"
		end
		if preset.maxDynamicLights < 0 or preset.afterimages < 0 then
			return false, name .. ": negative counts"
		end
	end
	return true, nil
end

return VisualQuality
