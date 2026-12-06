--!strict
--[[
	InventoryService – server-authoritative inventory and equipment (P2.2).

	Ownership:
	  - One Loadout state per player (60 inventory slots + 10 equipment slots), restored from
	    the character's session save (InventorySave) when the profile is ready.
	  - A global owner registry (item instance id -> player) guarantees an instance is owned by
	    at most one player; within a player Loadout guarantees one location.
	  - Items enter only through server code (GrantItem: Studio dev tools now, loot drops in
	    P2.3). There is NO production item-generation remote.

	Requests ("InventoryRequest", one table): checked in order – rate limit → shape
	(InventoryRequest.validate) → profile loaded → sequence number (replays) → revision and
	source item id (stale view) → alive (equipment changes) → Loadout transaction (atomic, no
	yielding). Every request gets exactly one "result" reply; a stale request also gets a full
	snapshot so the client reconciles.

	Items travel as ItemSerialize data (the client rebuilds tooltips with its own ItemDb).
	Sync ("InventorySync", server → owner): "full" snapshot on load / request / stale state,
	"delta" (changed slots only + the full inactive map) after each committed change. Every
	message carries the revision; the client applies only newer revisions.

	Stats: SetStatsProvider gives CharacterService the bonus attributes and global totals of
	ACTIVE equipment (Requirements.activeSet). It is recomputed whenever CharacterService
	refreshes (equip/unequip, level-up, attribute change, respawn). When the active set
	changes because of a level/attribute change, the client gets a delta with the new
	inactive map (red requirements).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local InventoryConfig = require(ReplicatedStorage.Shared.Config.Inventory)
local ItemsConfig = require(ReplicatedStorage.Shared.Config.Items.Items)
local EquipmentStats = require(ReplicatedStorage.Shared.Inventory.EquipmentStats)
local InventoryMessages = require(ReplicatedStorage.Shared.Inventory.InventoryMessages)
local InventoryRequest = require(ReplicatedStorage.Shared.Inventory.InventoryRequest)
local InventorySave = require(ReplicatedStorage.Shared.Inventory.InventorySave)
local Loadout = require(ReplicatedStorage.Shared.Inventory.Loadout)
local Requirements = require(ReplicatedStorage.Shared.Inventory.Requirements)
local ItemSerialize = require(ReplicatedStorage.Shared.Items.ItemSerialize)
local ItemValidate = require(ReplicatedStorage.Shared.Items.ItemValidate)
local Net = require(ReplicatedStorage.Shared.Net)
local RateLimiter = require(ReplicatedStorage.Shared.Util.RateLimiter)
local CharacterService = require(script.Parent.CharacterService)
local ItemService = require(script.Parent.ItemService)
local PlayerDataService = require(script.Parent.PlayerDataService)

local SLOTS = ItemsConfig.EquipmentSlots
local PROFILE_WAIT_SECONDS = 10

type Session = {
	state: Loadout.State,
	lastSeq: number,
	inactive: { [string]: { code: string, value: any } }, -- last sent inactive map
}

local InventoryService = {}

local sessions: { [Player]: Session } = {}
local owners: { [string]: Player } = {}
local limiter = RateLimiter.new(InventoryConfig.RequestBurst, InventoryConfig.RequestsPerSecond)
local syncEvent: RemoteEvent

local function character(player: Player): any
	return PlayerDataService.GetActiveCharacter(player)
end

local function context(player: Player): Loadout.Context
	local data = character(player)
	return {
		db = ItemService.GetDb(),
		items = ItemsConfig,
		config = InventoryConfig,
		level = if data then data.level else 1,
		attributes = if data then data.attributes else {},
	}
end

local function requirementContext(player: Player): Requirements.Context
	local ctx = context(player)
	return { db = ctx.db, level = ctx.level, attributes = ctx.attributes }
end

-- Inactive equipment slots with their first unmet requirement.
local function inactiveMap(player: Player, state: Loadout.State): { [string]: { code: string, value: any } }
	local rctx = requirementContext(player)
	local active, attributes = Requirements.activeSet(rctx, SLOTS, state.equipment)
	local out = {}
	for _, slot in SLOTS do
		local item = state.equipment[slot]
		if item and not active[slot] then
			local code, value = Requirements.unmet(rctx.db, item, rctx.level, attributes)
			out[slot] = { code = code or "Requirements", value = value }
		end
	end
	return out
end

local function sameInactive(a: { [string]: any }, b: { [string]: any }): boolean
	for slot, entry in a do
		local other = b[slot]
		if not other or other.code ~= entry.code or other.value ~= entry.value then
			return false
		end
	end
	for slot in b do
		if not a[slot] then
			return false
		end
	end
	return true
end

local function fullSnapshot(player: Player, session: Session): { [string]: any }
	local state = session.state
	local inventory = {}
	for index = 1, state.inventory.capacity do
		local item = state.inventory.slots[index]
		if item then
			table.insert(inventory, { slot = index, item = ItemSerialize.serialize(item) })
		end
	end
	local equipment = {}
	for _, slot in SLOTS do
		local item = state.equipment[slot]
		if item then
			table.insert(equipment, { slot = slot, item = ItemSerialize.serialize(item) })
		end
	end
	session.inactive = inactiveMap(player, state)
	return {
		kind = "full",
		rev = state.revision,
		capacity = state.inventory.capacity,
		inventory = inventory,
		equipment = equipment,
		inactive = session.inactive,
	}
end

local function sendFull(player: Player, session: Session)
	syncEvent:FireClient(player, fullSnapshot(player, session))
end

-- Changed slots between two committed states (reference comparison) as a delta message.
local function sendDelta(
	player: Player,
	session: Session,
	beforeSlots: { [number]: any },
	beforeEquipment: { [string]: any }
)
	local state = session.state
	local inventory = {}
	for index = 1, state.inventory.capacity do
		local now = state.inventory.slots[index]
		if now ~= beforeSlots[index] then
			table.insert(inventory, { slot = index, item = if now then ItemSerialize.serialize(now) else false })
		end
	end
	local equipment = {}
	for _, slot in SLOTS do
		local now = state.equipment[slot]
		if now ~= beforeEquipment[slot] then
			table.insert(equipment, { slot = slot, item = if now then ItemSerialize.serialize(now) else false })
		end
	end
	session.inactive = inactiveMap(player, state)
	syncEvent:FireClient(player, {
		kind = "delta",
		rev = state.revision,
		inventory = inventory,
		equipment = equipment,
		inactive = session.inactive,
	})
end

-- Writes the session save representation into the character data (memory only).
local function save(player: Player, session: Session)
	local data = character(player)
	if not data then
		return
	end
	local savedInventory, savedEquipment = InventorySave.save(session.state, SLOTS)
	data.inventory = savedInventory :: any
	data.equipment = savedEquipment :: any
end

local function reply(player: Player, seq: number?, ok: boolean, code: string?, detail: any?)
	syncEvent:FireClient(player, {
		kind = "result",
		seq = seq,
		ok = ok,
		reason = code,
		message = if ok then nil else InventoryMessages.text(code, detail),
	})
end

local function checkInvariantsInStudio(player: Player, session: Session)
	if not RunService:IsStudio() then
		return
	end
	local ok, problems = Loadout.checkInvariants(session.state, context(player))
	if not ok then
		warn("[InventoryService] ownership invariant violated: " .. problems[1])
	end
end

local CHANGES_EQUIPMENT = { Equip = true, Unequip = true, SwapEquip = true }

local function onRequest(player: Player, raw: unknown)
	if not limiter:allow(player) then
		reply(player, nil, false, "RateLimited")
		return
	end
	local session = sessions[player]
	local capacity = if session then session.state.inventory.capacity else InventoryConfig.Capacity
	local request, reason = InventoryRequest.validate(InventoryConfig, capacity, raw)
	if not request then
		reply(player, nil, false, reason)
		return
	end
	if not session then
		reply(player, request.seq, false, "NotReady")
		return
	end
	local ok, stateReason = InventoryRequest.checkState(request, session.state, session.lastSeq)
	if not ok then
		if stateReason == "Duplicate" then
			return -- replayed request: already answered once, ignore silently
		end
		session.lastSeq = request.seq
		reply(player, request.seq, false, stateReason)
		sendFull(player, session)
		return
	end
	session.lastSeq = request.seq
	if request.action == "Sync" then
		sendFull(player, session)
		reply(player, request.seq, true)
		return
	end
	if CHANGES_EQUIPMENT[request.action] and not CharacterService.IsAlive(player) then
		reply(player, request.seq, false, "Dead")
		return
	end

	local state = session.state
	local beforeSlots, beforeEquipment = state.inventory.slots, state.equipment
	local result = InventoryRequest.apply(state, context(player), request)
	if not result.ok then
		reply(player, request.seq, false, result.reason, result.detail)
		return
	end
	checkInvariantsInStudio(player, session)
	save(player, session)
	if CHANGES_EQUIPMENT[request.action] then
		CharacterService.RefreshStats(player, false)
	end
	sendDelta(player, session, beforeSlots, beforeEquipment)
	reply(player, request.seq, true)
end

-- Stats provider for CharacterService (see header).
local function provideStats(player: Player): CharacterService.EquipmentContribution?
	local session = sessions[player]
	if not session then
		return nil
	end
	local rctx = requirementContext(player)
	local active = Requirements.activeSet(rctx, SLOTS, session.state.equipment)
	local summary = EquipmentStats.collect(rctx.db, SLOTS, session.state.equipment, active)
	-- A level / attribute change can (de)activate items: tell the owner (red requirements).
	local inactive = inactiveMap(player, session.state)
	if not sameInactive(inactive, session.inactive) then
		session.inactive = inactive
		task.defer(function()
			if sessions[player] == session then
				syncEvent:FireClient(player, {
					kind = "delta",
					rev = session.state.revision,
					inventory = {},
					equipment = {},
					inactive = session.inactive,
				})
			end
		end)
	end
	return {
		attributes = summary.attributes,
		totals = summary.totals,
		reserved = EquipmentStats.reserved(summary.totals),
	}
end

local function releaseOwnership(state: Loadout.State)
	for _, id in Loadout.itemIds(state) do
		owners[id] = nil
	end
end

local function loadPlayer(player: Player)
	if sessions[player] then
		return
	end
	local data = character(player)
	local waited = 0
	while not data and waited < PROFILE_WAIT_SECONDS and player.Parent == Players do
		waited += task.wait(0.1)
		data = character(player)
	end
	if not data or player.Parent ~= Players or sessions[player] then
		return
	end
	local db = ItemService.GetDb()
	local state, quarantine, notes =
		InventorySave.load(db, ItemsConfig, InventoryConfig, data.inventory, data.equipment)
	-- Instances already owned by another player in this server are quarantined too.
	for _, id in Loadout.itemIds(state) do
		if owners[id] and owners[id] ~= player then
			local where, at = Loadout.locate(state, id)
			local item = if where == "inventory" then state.inventory.slots[at] else state.equipment[at]
			if where == "inventory" then
				state.inventory.slots[at] = nil
			else
				state.equipment[at] = nil
			end
			table.insert(quarantine, { reason = "item owned by another player: " .. id, data = item })
		else
			owners[id] = player
		end
	end
	data.quarantine = data.quarantine or {}
	for _, entry in quarantine do
		if #data.quarantine < InventorySave.MaxQuarantine then
			table.insert(data.quarantine, entry)
		end
	end
	if #notes > 0 and RunService:IsStudio() then
		warn(string.format("[InventoryService] %s: %d restore note(s), first: %s", player.Name, #notes, notes[1]))
	end
	local session: Session = { state = state, lastSeq = 0, inactive = {} }
	sessions[player] = session
	save(player, session)
	CharacterService.RefreshStats(player, false)
	sendFull(player, session)
end

local function onPlayerRemoving(player: Player)
	local session = sessions[player]
	if session then
		save(player, session) -- session representation (no DataStore yet)
		releaseOwnership(session.state)
	end
	sessions[player] = nil
	limiter:remove(player)
end

-- Server API ------------------------------------------------------------------------------

--[[
	Adds a validated item to the player's inventory (first empty slot). Server code only.
	Returns (ok, reason). Rejects preview items, invalid items and ids owned anywhere.
]]
function InventoryService.GrantItem(player: Player, item: any): (boolean, string?)
	local session = sessions[player]
	if not session then
		return false, "NotReady"
	end
	if type(item) ~= "table" or item.origin == "Dev" then
		return false, "PreviewItem"
	end
	local valid = ItemValidate.validate(ItemService.GetDb(), item)
	if not valid then
		return false, "InvalidItem"
	end
	if owners[item.id] then
		return false, "DuplicateItem"
	end
	local state = session.state
	local beforeSlots, beforeEquipment = state.inventory.slots, state.equipment
	local slots = table.clone(beforeSlots)
	local index = nil
	for i = 1, state.inventory.capacity do
		if slots[i] == nil then
			index = i
			break
		end
	end
	if not index then
		return false, "InventoryFull"
	end
	slots[index] = item
	state.inventory.slots = slots
	state.revision += 1
	owners[item.id] = player
	checkInvariantsInStudio(player, session)
	save(player, session)
	sendDelta(player, session, beforeSlots, beforeEquipment)
	return true, nil
end

-- Studio tools: replaces the whole state via a mutator that receives a working copy.
-- `mutate(slots, equipment)` returns removed items (ownership released) or nil.
function InventoryService.DevMutate(player: Player, mutate: (any, any) -> { any }?): boolean
	local session = sessions[player]
	if not session or not RunService:IsStudio() then
		return false
	end
	local state = session.state
	local beforeSlots, beforeEquipment = state.inventory.slots, state.equipment
	local slots, equipment = table.clone(beforeSlots), table.clone(beforeEquipment)
	local removed = mutate(slots, equipment)
	local candidate: Loadout.State = {
		inventory = { capacity = state.inventory.capacity, slots = slots },
		equipment = equipment,
		revision = state.revision,
	}
	local ok, problems = Loadout.checkInvariants(candidate, context(player))
	if not ok then
		warn("[InventoryService] dev change rejected: " .. problems[1])
		return false
	end
	state.inventory.slots = slots
	state.equipment = equipment
	state.revision += 1
	for _, item in removed or {} do
		owners[item.id] = nil
	end
	save(player, session)
	CharacterService.RefreshStats(player, false)
	sendDelta(player, session, beforeSlots, beforeEquipment)
	return true
end

-- Read-only access for Studio tools and diagnostics.
function InventoryService.GetState(player: Player): Loadout.State?
	local session = sessions[player]
	return if session then session.state else nil
end

function InventoryService.GetContext(player: Player): Loadout.Context
	return context(player)
end

function InventoryService.GetInactive(player: Player): { [string]: any }
	local session = sessions[player]
	return if session then inactiveMap(player, session.state) else {}
end

-- Owner registry check: every owned id maps to its player and appears once.
function InventoryService.CheckOwnership(player: Player): (boolean, { string })
	local session = sessions[player]
	if not session then
		return false, { "no inventory session" }
	end
	local ok, problems = Loadout.checkInvariants(session.state, context(player))
	for _, id in Loadout.itemIds(session.state) do
		if owners[id] ~= player then
			ok = false
			table.insert(problems, "owner registry mismatch for " .. id)
		end
	end
	return ok, problems
end

function InventoryService.Init()
	syncEvent = Net.event("InventorySync")
	Net.event("InventoryRequest").OnServerEvent:Connect(onRequest)
	CharacterService.SetStatsProvider(provideStats)
end

function InventoryService.Start()
	Players.PlayerAdded:Connect(function(player)
		task.spawn(loadPlayer, player)
	end)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	for _, player in Players:GetPlayers() do
		task.spawn(loadPlayer, player)
	end
end

return InventoryService
