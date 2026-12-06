--!strict
--[[
	ItemIds – unique item instance identifiers (P2.1). Pure Luau, unit-tested.

	Format: "<server token>-<counter in base 36>", e.g. "9f3a1c7e2b40-1a".
	The server creates ONE source per server with a random token (HttpService GUID) and a
	counter, so ids never repeat within a server and collide across servers only if two random
	tokens collide. Ids are opaque: never derived from names or array positions, never chosen
	by a client. Future persistence (P2.2+) re-checks uniqueness when items are loaded.
]]

local ItemIds = {}

local MAX_TOKEN = 16
local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"

local function base36(value: number): string
	if value == 0 then
		return "0"
	end
	local out = ""
	while value > 0 do
		local digit = value % 36
		out = string.sub(DIGITS, digit + 1, digit + 1) .. out
		value = (value - digit) / 36
	end
	return out
end

export type Source = { next: () -> string, count: () -> number }

function ItemIds.newSource(token: string): Source
	assert(type(token) == "string" and #token >= 1 and #token <= MAX_TOKEN, "ItemIds: bad token")
	assert(string.match(token, "^%w+$") ~= nil, "ItemIds: token must be alphanumeric")
	token = string.lower(token)
	local counter = 0
	return {
		next = function(): string
			counter += 1
			return token .. "-" .. base36(counter)
		end,
		count = function(): number
			return counter
		end,
	}
end

function ItemIds.isValid(id: any, maxLength: number): boolean
	return type(id) == "string" and #id >= 3 and #id <= maxLength and string.match(id, "^[%l%d]+%-[%l%d]+$") ~= nil
end

return ItemIds
