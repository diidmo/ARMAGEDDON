--!strict
--[[
	RemoteGuard – cheap type and range checks for client → server remote arguments (M10).
	Every check is O(1) (string length is read, never scanned) so invalid requests cost almost
	nothing to reject. Pure Luau (no Roblox APIs); unit-tested. Vector3 arguments are checked
	component-wise with isFiniteNumber by the caller (typeof is a Roblox API).
]]

local RemoteGuard = {}

function RemoteGuard.isFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

-- Non-empty string of at most maxLength bytes.
function RemoteGuard.isShortString(value: any, maxLength: number): boolean
	return type(value) == "string" and #value > 0 and #value <= maxLength
end

-- Whole number within [low, high].
function RemoteGuard.isWholeInRange(value: any, low: number, high: number): boolean
	return RemoteGuard.isFiniteNumber(value) and value % 1 == 0 and value >= low and value <= high
end

function RemoteGuard.isFiniteXYZ(x: any, y: any, z: any): boolean
	return RemoteGuard.isFiniteNumber(x) and RemoteGuard.isFiniteNumber(y) and RemoteGuard.isFiniteNumber(z)
end

return RemoteGuard
