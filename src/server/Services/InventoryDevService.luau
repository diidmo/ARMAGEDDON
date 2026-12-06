--!strict
--[[
	InventoryDevService – STUDIO ONLY inventory and equipment tools (P2.2).

	Registers the "InventoryDev" RemoteFunction with DevService, which creates it only when
	RunService:IsStudio() is true – a published game has no way to create items. Every
	request is one table { action = string, ... }; the action is checked against a whitelist
	and generation parameters go through Shared/Items/ItemDevRequest (the Item Inspector's
	validator). Items always come from server generation or Shared/Inventory/DevLoadouts with a
	fresh server id and origin "DevGrant" – the client never sends item data.

	Replies: { ok, lines = { string }, error = string? } (printed by the client panel).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local InventoryConfig = require(ReplicatedStorage.Shared.Config.Inventory)
local ItemsConfig = require(ReplicatedStorage.Shared.Config.Items.Items)
local DevLoadouts = require(ReplicatedStorage.Shared.Inventory.DevLoadouts)
local EquipmentStats = require(ReplicatedStorage.Shared.Inventory.EquipmentStats)
local InventorySave = require(ReplicatedStorage.Shared.Inventory.InventorySave)
local Requirements = require(ReplicatedStorage.Shared.Inventory.Requirements)
local ItemDevRequest = require(ReplicatedStorage.Shared.Items.ItemDevRequest)
local ItemNames = require(ReplicatedStorage.Shared.Items.ItemNames)
local ItemSerialize = require(ReplicatedStorage.Shared.Items.ItemSerialize)
local CharacterService = require(script.Parent.CharacterService)
local DevService = require(script.Parent.DevService)
local InventoryService = require(script.Parent.InventoryService)
local ItemDevService = require(script.Parent.ItemDevService)
local ItemService = require(script.Parent.ItemService)

local SLOTS = ItemsConfig.EquipmentSlots
local COOLDOWN = 0.25 -- seconds between tool requests per player

local InventoryDevService = {}

local lastRequest: { [Player]: number } = {}

local function describe(item: any): string
	local db = ItemService.GetDb()
	return string.format("%s [%s] ilvl %d (%s)", ItemNames.displayName(db, item), item.rarity, item.itemLevel, item.id)
end

local function grantAll(player: Player, items: { any }): { string }
	local lines = {}
	for _, item in items do
		local ok, reason = InventoryService.GrantItem(player, item)
		table.insert(lines, (if ok then "+ " else "! " .. tostring(reason) .. ": ") .. describe(item))
		if reason == "InventoryFull" then
			table.insert(lines, "Inventory full – remaining items not granted")
			break
		end
	end
	return lines
end

-- Deep copy (serialize → deserialize) with a fresh id; the preview itself is never granted.
local function copyAsGrant(item: any): any
	local copy = ItemSerialize.deserialize(ItemService.GetDb(), ItemSerialize.serialize(item))
	if not copy then
		return nil
	end
	copy.id = ItemService.NewId()
	copy.origin = "DevGrant"
	return copy
end

local function generationParams(request: any): { [string]: any }
	return {
		itemLevel = request.itemLevel,
		category = request.category,
		typeId = request.typeId,
		baseId = request.baseId,
		rarity = request.rarity,
		quality = request.quality,
		origin = "DevGrant",
	}
end

local ACTIONS: { [string]: (Player, any) -> { [string]: any } } = {}

ACTIONS.GrantPreview = function(player)
	local preview = ItemDevService.GetPreview(player)
	if not preview then
		return { ok = false, error = "generate an item in the Item Inspector first" }
	end
	local copy = copyAsGrant(preview)
	if not copy then
		return { ok = false, error = "preview item could not be copied" }
	end
	return { ok = true, lines = grantAll(player, { copy }) }
end

ACTIONS.GenerateGrant = function(player, raw)
	local db = ItemService.GetDb()
	local params = table.clone(raw)
	params.action = "Generate"
	local request, reason = ItemDevRequest.validate(db, params)
	if not request then
		return { ok = false, error = reason }
	end
	local item, info = ItemService.Generate(generationParams(request))
	if not item then
		return { ok = false, error = tostring(info) }
	end
	return { ok = true, lines = grantAll(player, { item }) }
end

local function grantKit(kitId: string)
	return function(player: Player)
		local items = DevLoadouts.build(ItemService.GetDb(), ItemsConfig, kitId, ItemService.NewId)
		return { ok = true, lines = grantAll(player, items or {}) }
	end
end
ACTIONS.GrantStarter = grantKit("Starter")
ACTIONS.GrantCaster = grantKit("Caster")
ACTIONS.GrantHighLevel = grantKit("HighLevel")

ACTIONS.Fill = function(player)
	local state = InventoryService.GetState(player)
	if not state then
		return { ok = false, error = "inventory not loaded" }
	end
	local granted = 0
	local free = state.inventory.capacity
	for index = 1, state.inventory.capacity do
		if state.inventory.slots[index] then
			free -= 1
		end
	end
	for _ = 1, math.min(free, InventoryConfig.DevFillMaxItems) do
		local item = ItemService.Generate({ itemLevel = math.random(1, 100), origin = "DevGrant" })
		if item and InventoryService.GrantItem(player, item) then
			granted += 1
		end
	end
	return { ok = true, lines = { string.format("Granted %d random item(s)", granted) } }
end

ACTIONS.ClearInventory = function(player)
	local ok = InventoryService.DevMutate(player, function(slots)
		local removed = {}
		for index, item in slots do
			table.insert(removed, item)
			slots[index] = nil
		end
		return removed
	end)
	return { ok = ok, lines = { if ok then "Inventory cleared" else "failed" } }
end

ACTIONS.ClearEquipment = function(player)
	local ok = InventoryService.DevMutate(player, function(_, equipment)
		local removed = {}
		for slot, item in equipment do
			table.insert(removed, item)
			equipment[slot] = nil
		end
		return removed
	end)
	return { ok = ok, lines = { if ok then "Equipment cleared (items deleted)" else "failed" } }
end

ACTIONS.UnequipAll = function(player)
	local state = InventoryService.GetState(player)
	if not state then
		return { ok = false, error = "inventory not loaded" }
	end
	local capacity = state.inventory.capacity
	local moved = 0
	local ok = InventoryService.DevMutate(player, function(slots, equipment)
		for _, slot in SLOTS do
			local item = equipment[slot]
			if item then
				for index = 1, capacity do
					if slots[index] == nil then
						slots[index] = item
						equipment[slot] = nil
						moved += 1
						break
					end
				end
			end
		end
		return nil
	end)
	local remaining = 0
	for _ in state.equipment do
		remaining += 1
	end
	return {
		ok = ok,
		lines = { string.format("Unequipped %d item(s); %d left (inventory full?)", moved, remaining) },
	}
end

ACTIONS.PrintInventory = function(player)
	local state = InventoryService.GetState(player)
	if not state then
		return { ok = false, error = "inventory not loaded" }
	end
	local lines = { string.format("Inventory rev %d, capacity %d", state.revision, state.inventory.capacity) }
	for index = 1, state.inventory.capacity do
		local item = state.inventory.slots[index]
		if item then
			table.insert(lines, string.format("  [%02d] %s", index, describe(item)))
		end
	end
	return { ok = true, lines = lines }
end

ACTIONS.PrintEquipment = function(player)
	local state = InventoryService.GetState(player)
	if not state then
		return { ok = false, error = "inventory not loaded" }
	end
	local inactive = InventoryService.GetInactive(player)
	local lines = { "Equipment rev " .. state.revision }
	for _, slot in SLOTS do
		local item = state.equipment[slot]
		local note = if inactive[slot]
			then string.format("  INACTIVE (%s %s)", inactive[slot].code, tostring(inactive[slot].value))
			else ""
		table.insert(lines, string.format("  %-9s %s%s", slot, if item then describe(item) else "—", note))
	end
	table.insert(lines, "  Wings     (placeholder – no wing items in P2.2)")
	return { ok = true, lines = lines }
end

ACTIONS.ValidateOwnership = function(player)
	local ok, problems = InventoryService.CheckOwnership(player)
	local lines = { if ok then "Ownership invariants OK" else "Ownership problems:" }
	for _, problem in problems do
		table.insert(lines, "  " .. problem)
	end
	return { ok = true, lines = lines }
end

ACTIONS.PrintStats = function(player)
	local state = InventoryService.GetState(player)
	if not state then
		return { ok = false, error = "inventory not loaded" }
	end
	local ctx = InventoryService.GetContext(player)
	local rctx = { db = ctx.db, level = ctx.level, attributes = ctx.attributes }
	local active = Requirements.activeSet(rctx, SLOTS, state.equipment)
	local summary = EquipmentStats.collect(ctx.db, SLOTS, state.equipment, active)
	local lines = { "Equipment stat contributions (active items, global modifiers):" }
	for _, source in summary.sources do
		table.insert(
			lines,
			string.format(
				"  %-9s %-22s %-9s %g  [%s]",
				source.slot,
				source.stat,
				source.op,
				source.value,
				EquipmentStats.status(source.stat, "Global")
			)
		)
	end
	local parts = {}
	for _, id in Requirements.Attributes do
		table.insert(parts, string.format("%s +%g", id, summary.attributes[id] or 0))
	end
	table.insert(lines, "Bonus attributes: " .. table.concat(parts, ", "))
	local stats = CharacterService.GetStats(player)
	if stats then
		table.insert(
			lines,
			string.format(
				"Totals: life %d, mana %d, spell +%.0f%%, holy +%.0f%%, crit +%.0f%%, crit multi +%.0f%%, cast speed +%.0f%%, move x%.2f",
				stats.maxLife,
				stats.maxMana,
				stats.increasedSpellDamage * 100,
				stats.increasedHolyDamage * 100,
				stats.increasedCritChance * 100,
				stats.addedCritMultiplier * 100,
				stats.increasedCastSpeed * 100,
				stats.movementSpeedMultiplier
			)
		)
	end
	return { ok = true, lines = lines }
end

ACTIONS.RoundTrip = function(player)
	local state = InventoryService.GetState(player)
	if not state then
		return { ok = false, error = "inventory not loaded" }
	end
	local ctx = InventoryService.GetContext(player)
	local savedInventory, savedEquipment = InventorySave.save(state, SLOTS)
	local restored, quarantine =
		InventorySave.load(ctx.db, ItemsConfig, InventoryConfig, savedInventory, savedEquipment)
	local same = #quarantine == 0
	for index = 1, state.inventory.capacity do
		local a, b = state.inventory.slots[index], restored.inventory.slots[index]
		if (a == nil) ~= (b == nil) or (a and b and a.id ~= b.id) then
			same = false
		end
	end
	for _, slot in SLOTS do
		local a, b = state.equipment[slot], restored.equipment[slot]
		if (a == nil) ~= (b == nil) or (a and b and a.id ~= b.id) then
			same = false
		end
	end
	return {
		ok = true,
		lines = {
			if same
				then "Save round trip OK (same items, same slots)"
				else string.format("Save round trip MISMATCH (%d quarantined)", #quarantine),
		},
	}
end

local function handle(player: Player, raw: any): { [string]: any }
	if type(raw) ~= "table" or type(raw.action) ~= "string" or #raw.action > InventoryConfig.MaxActionLength then
		return { ok = false, error = "bad request" }
	end
	local action = ACTIONS[raw.action]
	if not action then
		return { ok = false, error = "unknown action" }
	end
	local now = os.clock()
	if now - (lastRequest[player] or 0) < COOLDOWN then
		return { ok = false, error = "too fast" }
	end
	lastRequest[player] = now
	return action(player, raw)
end

-- Action ids, for tests / the client panel.
function InventoryDevService.Actions(): { string }
	local list = {}
	for id in ACTIONS do
		table.insert(list, id)
	end
	table.sort(list)
	return list
end

function InventoryDevService.Init()
	-- Registered everywhere; DevService only creates the RemoteFunction inside Studio.
	DevService.RegisterFunction("InventoryDev", handle)
end

function InventoryDevService.Start()
	if not RunService:IsStudio() then
		return
	end
	Players.PlayerRemoving:Connect(function(player)
		lastRequest[player] = nil
	end)
end

return InventoryDevService
