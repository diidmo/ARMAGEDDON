--!strict
-- The string require is the Lune (unit test) path; Roblox always takes the script branch.
--# selene: allow(incorrect_standard_library_use)
--[[
	InventoryRequest – strict validation of client inventory requests (P2.2). Pure Luau,
	unit-tested. The client sends ONE table per request; it only names an action and slot
	positions (plus the instance id it believes is there) – never item data.

	{ seq = <whole 1..2^31-1, strictly increasing per player>,
	  rev = <whole ≥ 0, the inventory revision the client is looking at>,
	  action = "Move" | "Equip" | "Unequip" | "SwapEquip" | "Sort" | "Sync",
	  from / to / index = inventory slot (whole number 1..capacity),
	  slot / fromSlot / toSlot = equipment slot id (string ≤ 16),
	  itemId = instance id the client expects at the source (string ≤ 40) }

	Shape checks happen here (types, finite whole numbers, bounds, known action, only known
	keys). Server-state checks (seq order, revision, item id at the source, alive) happen in
	InventoryService, then Inventory/Loadout applies the rules atomically.
]]

local Loadout = if script then require(script.Parent.Loadout) else require("./Loadout")

local InventoryRequest = {}

InventoryRequest.Actions = table.freeze({
	Move = table.freeze({ from = "index", to = "index", itemId = "id" }),
	Equip = table.freeze({ index = "index", slot = "slot?", itemId = "id" }),
	Unequip = table.freeze({ slot = "slot", index = "index?", itemId = "id" }),
	SwapEquip = table.freeze({ fromSlot = "slot", toSlot = "slot", itemId = "id" }),
	Sort = table.freeze({}),
	Sync = table.freeze({}),
})

local MAX_SEQ = 2 ^ 31 - 1
local MAX_SLOT_LENGTH = 16

local function isWhole(value: any, low: number, high: number): boolean
	return type(value) == "number" and value == value and value % 1 == 0 and value >= low and value <= high
end

local function isShortString(value: any, maxLength: number): boolean
	return type(value) == "string" and #value >= 1 and #value <= maxLength
end

--[[
	Returns (request, nil) with a clean copy, or (nil, reason).
	config = Config/Inventory, capacity = the player's current inventory capacity.
]]
function InventoryRequest.validate(config: any, capacity: number, raw: any): (any?, string?)
	if type(raw) ~= "table" then
		return nil, "Malformed"
	end
	local action = raw.action
	if not isShortString(action, config.MaxActionLength) then
		return nil, "Malformed"
	end
	local spec = InventoryRequest.Actions[action]
	if not spec then
		return nil, "UnknownAction"
	end
	if not isWhole(raw.seq, 1, MAX_SEQ) then
		return nil, "Malformed"
	end
	if not isWhole(raw.rev, 0, MAX_SEQ) then
		return nil, "Malformed"
	end
	local clean: { [string]: any } = { action = action, seq = raw.seq, rev = raw.rev }
	for key in raw do
		if key ~= "action" and key ~= "seq" and key ~= "rev" and spec[key] == nil then
			return nil, "Malformed"
		end
	end
	for key, kind in spec do
		local value = raw[key]
		local optional = string.sub(kind, -1) == "?"
		local base = if optional then string.sub(kind, 1, -2) else kind
		if value == nil then
			if not optional then
				return nil, "Malformed"
			end
		elseif base == "index" then
			if not isWhole(value, 1, capacity) then
				return nil, "InvalidSlot"
			end
			clean[key] = value
		elseif base == "slot" then
			if not isShortString(value, MAX_SLOT_LENGTH) then
				return nil, "InvalidEquipmentSlot"
			end
			clean[key] = value
		elseif base == "id" then
			if not isShortString(value, config.MaxItemIdLength) then
				return nil, "Malformed"
			end
			clean[key] = value
		end
	end
	return clean, nil
end

--[[
	Server-state checks after validate():
	  - seq must be greater than the last accepted seq (replays / duplicates → "Duplicate")
	  - rev must equal the current revision (except "Sync") → "Stale"
	  - itemId must be the instance at the source position → "Stale"
	Returns (ok, reason).
]]
function InventoryRequest.checkState(request: any, state: Loadout.State, lastSeq: number): (boolean, string?)
	if request.seq <= lastSeq then
		return false, "Duplicate"
	end
	if request.action == "Sync" then
		return true, nil
	end
	if request.rev ~= state.revision then
		return false, "Stale"
	end
	local source: any = nil
	if request.action == "Move" then
		source = state.inventory.slots[request.from]
	elseif request.action == "Equip" then
		source = state.inventory.slots[request.index]
	elseif request.action == "Unequip" then
		source = state.equipment[request.slot]
	elseif request.action == "SwapEquip" then
		source = state.equipment[request.fromSlot]
	else
		return true, nil -- Sort: no source item
	end
	if request.itemId ~= nil and (source == nil or source.id ~= request.itemId) then
		return false, "Stale"
	end
	return true, nil
end

-- Applies a validated, state-checked request through Loadout (atomic).
function InventoryRequest.apply(state: Loadout.State, ctx: Loadout.Context, request: any): Loadout.Result
	local action = request.action
	if action == "Move" then
		return Loadout.moveInventory(state, request.from, request.to)
	elseif action == "Equip" then
		return Loadout.equip(state, ctx, request.index, request.slot)
	elseif action == "Unequip" then
		return Loadout.unequip(state, ctx, request.slot, request.index)
	elseif action == "SwapEquip" then
		return Loadout.swapEquipment(state, ctx, request.fromSlot, request.toSlot)
	elseif action == "Sort" then
		return Loadout.sort(state, ctx)
	end
	return { ok = true } -- Sync: nothing to change
end

return InventoryRequest
