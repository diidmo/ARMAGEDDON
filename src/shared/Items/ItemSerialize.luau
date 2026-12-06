--!strict
-- The string require is the Lune (unit test) path; Roblox always takes the script branch.
--# selene: allow(incorrect_standard_library_use)
--[[
	ItemSerialize – versioned item serialization (P2.1). Pure Luau, unit-tested.

	serialize(item) -> plain data table (strings, numbers, arrays; no functions, no shared
	                   references) – what a future DataStore profile will store.
	deserialize(db, data) -> (item?, error?)
	  1. structural copy with limits (depth 4, 256 values, strings <= 64 bytes, only plain
	     data types) – malformed or hostile data is rejected safely, never errors
	  2. schema version: older versions are upgraded through Migrations (one step per
	     version); newer or unknown versions are rejected
	  3. full ItemValidate check – unknown bases, affixes or uniques are rejected, never
	     regenerated; rolled values are kept exactly (no reroll)

	Migration rule (docs/TECHNICAL_DESIGN.md): bump Config/Items/Items.SchemaVersion and add
	Migrations[oldVersion] = function(data) -> data converting oldVersion to oldVersion + 1.
]]

local ItemValidate = if script then require(script.Parent.ItemValidate) else require("./ItemValidate")

local ItemSerialize = {}

local MAX_DEPTH = 4
local MAX_VALUES = 256
local MAX_STRING = 64

-- [fromVersion] = function(data) return upgraded data end. Version 1 is the first format.
ItemSerialize.Migrations = {} :: { [number]: (any) -> any }

local function copy(value: any, depth: number, budget: { n: number }): (any, string?)
	budget.n += 1
	if budget.n > MAX_VALUES then
		return nil, "too many values"
	end
	local kind = type(value)
	if kind == "number" then
		if value ~= value or value == math.huge or value == -math.huge then
			return nil, "non-finite number"
		end
		return value, nil
	elseif kind == "string" then
		if #value > MAX_STRING then
			return nil, "string too long"
		end
		return value, nil
	elseif kind == "boolean" then
		return value, nil
	elseif kind == "table" then
		if depth >= MAX_DEPTH then
			return nil, "nested too deeply"
		end
		local out = {}
		for key, child in value do
			if type(key) ~= "string" and type(key) ~= "number" then
				return nil, "invalid key type"
			end
			local copied, err = copy(child, depth + 1, budget)
			if err then
				return nil, err
			end
			out[key] = copied
		end
		return out, nil
	end
	return nil, "unsupported value type " .. kind
end

function ItemSerialize.serialize(item: any): { [string]: any }
	local data, err = copy(item, 0, { n = 0 })
	assert(data and not err, "ItemSerialize: item is not plain data: " .. tostring(err))
	return data
end

function ItemSerialize.deserialize(db: any, data: any): (any?, string?)
	if type(data) ~= "table" then
		return nil, "data is not a table"
	end
	local item, err = copy(data, 0, { n = 0 })
	if err then
		return nil, err
	end
	local version = item.schema
	if type(version) ~= "number" or version % 1 ~= 0 or version < 0 then
		return nil, "missing schema version"
	end
	while version < db.config.SchemaVersion do
		local migrate = ItemSerialize.Migrations[version]
		if not migrate then
			return nil, "no migration from schema " .. version
		end
		item = migrate(item)
		version += 1
		item.schema = version
	end
	if version > db.config.SchemaVersion then
		return nil, "item from a newer schema " .. version
	end
	local ok, problems = ItemValidate.validate(db, item)
	if not ok then
		return nil, problems[1].code .. ": " .. problems[1].message
	end
	return item, nil
end

-- Deep structural equality (tests and round-trip checks).
function ItemSerialize.equal(a: any, b: any): boolean
	if type(a) ~= type(b) then
		return false
	end
	if type(a) ~= "table" then
		return a == b
	end
	for key, value in a do
		if not ItemSerialize.equal(value, b[key]) then
			return false
		end
	end
	for key in b do
		if a[key] == nil then
			return false
		end
	end
	return true
end

return ItemSerialize
