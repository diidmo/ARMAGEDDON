--!strict
--[[
	UIMath – pure helpers for UI controls (P2.1): slider mapping and snapping, number input
	parsing, percentage text and screen scaling. No Roblox APIs – unit-tested.
]]

local UIMath = {}

function UIMath.clamp(value: number, low: number, high: number): number
	return math.max(low, math.min(high, value))
end

-- Snap to the step grid starting at `low`, then clamp.
function UIMath.snap(value: number, low: number, high: number, step: number): number
	if step <= 0 then
		return UIMath.clamp(value, low, high)
	end
	local snapped = low + math.floor((value - low) / step + 0.5) * step
	snapped = math.floor(snapped * 1e6 + 0.5) / 1e6
	return UIMath.clamp(snapped, low, high)
end

-- Slider position (0..1) -> value on the step grid.
function UIMath.fractionToValue(fraction: number, low: number, high: number, step: number): number
	return UIMath.snap(low + UIMath.clamp(fraction, 0, 1) * (high - low), low, high, step)
end

function UIMath.valueToFraction(value: number, low: number, high: number): number
	if high <= low then
		return 0
	end
	return UIMath.clamp((value - low) / (high - low), 0, 1)
end

-- Parses typed text into a whole number within [low, high]; nil when not a number.
function UIMath.parseWhole(text: string, low: number, high: number): number?
	local cleaned = string.gsub(text, "[%s%%,]", "")
	local value = tonumber(cleaned)
	if value == nil or value ~= value or value == math.huge or value == -math.huge then
		return nil
	end
	return UIMath.clamp(math.floor(value + 0.5), low, high)
end

function UIMath.percentText(value: number): string
	return string.format("%d%%", math.floor(value + 0.5))
end

-- UI scale for a viewport height.
function UIMath.screenScale(viewportHeight: number, reference: number, minScale: number, maxScale: number): number
	if viewportHeight <= 0 then
		return 1
	end
	return UIMath.clamp(viewportHeight / reference, minScale, maxScale)
end

return UIMath
