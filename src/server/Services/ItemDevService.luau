--!strict
--[[
	ItemDevService – STUDIO ONLY Item Inspector backend (P2.1).

	Registers the "ItemInspect" RemoteFunction with DevService, which creates it only when
	RunService:IsStudio() is true (never in a published game). Every request is validated by
	Shared/Items/ItemDevRequest before anything is generated; batches are capped at
	Config/Items/Items.MaxBatch and rate-limited per player.

	Preview items: origin "Dev", kept per player only so Validate / Round Trip can act on the
	last generated item. They are never given to the player, persisted, equipped or traded,
	and they grant no gameplay power. The client never sends item data back.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local ItemBatch = require(ReplicatedStorage.Shared.Items.ItemBatch)
local ItemDevRequest = require(ReplicatedStorage.Shared.Items.ItemDevRequest)
local ItemPresent = require(ReplicatedStorage.Shared.Items.ItemPresent)
local ItemSerialize = require(ReplicatedStorage.Shared.Items.ItemSerialize)
local ItemValidate = require(ReplicatedStorage.Shared.Items.ItemValidate)
local DevService = require(script.Parent.DevService)
local ItemService = require(script.Parent.ItemService)

local BATCH_COOLDOWN = 1.0 -- seconds between batch requests per player
local MAX_PROBLEMS = 8

local ItemDevService = {}

local previews: { [Player]: any } = {}
local lastBatch: { [Player]: number } = {}

local function generationParams(request: any): { [string]: any }
	return {
		itemLevel = request.itemLevel,
		category = request.category,
		typeId = request.typeId,
		baseId = request.baseId,
		rarity = request.rarity,
		quality = request.quality,
		origin = "Dev",
	}
end

local function problemsList(problems: { any }): { string }
	local out = {}
	for index, problem in problems do
		if index > MAX_PROBLEMS then
			table.insert(out, string.format("… and %d more", #problems - MAX_PROBLEMS))
			break
		end
		table.insert(out, problem.code .. ": " .. problem.message)
	end
	return out
end

local function handle(player: Player, raw: any): { [string]: any }
	local db = ItemService.GetDb()
	local request, reason = ItemDevRequest.validate(db, raw)
	if not request then
		return { ok = false, error = reason }
	end
	local action = request.action
	if action == "Generate" then
		local item, info = ItemService.Generate(generationParams(request))
		if not item then
			return { ok = false, error = tostring(info) }
		end
		previews[player] = item
		return {
			ok = true,
			view = ItemPresent.present(db, item),
			data = ItemSerialize.serialize(item),
			exhausted = info.exhausted,
		}
	elseif action == "Batch" then
		local now = os.clock()
		if now - (lastBatch[player] or 0) < BATCH_COOLDOWN then
			return { ok = false, error = "wait a second between batches" }
		end
		lastBatch[player] = now
		local report = ItemBatch.new()
		local params = generationParams(request)
		local started = os.clock()
		for _ = 1, request.count do
			local item, info = ItemService.Generate(params)
			ItemBatch.record(report, db, item, if item then info else nil)
		end
		local lines = ItemBatch.summary(report)
		table.insert(lines, string.format("Server time: %.0f ms", (os.clock() - started) * 1000))
		return { ok = true, lines = lines }
	elseif action == "Validate" then
		local item = previews[player]
		if not item then
			return { ok = false, error = "generate an item first" }
		end
		local valid, problems = ItemValidate.validate(db, item)
		return { ok = true, valid = valid, problems = problemsList(problems) }
	elseif action == "RoundTrip" then
		local item = previews[player]
		if not item then
			return { ok = false, error = "generate an item first" }
		end
		local restored, err = ItemSerialize.deserialize(db, ItemSerialize.serialize(item))
		local equal = restored ~= nil and ItemSerialize.equal(restored, item)
		return { ok = true, roundTrip = equal, error = err }
	elseif action == "Clear" then
		previews[player] = nil
		return { ok = true }
	end
	return { ok = false, error = "unknown action" }
end

-- P2.2: the player's current preview item (origin "Dev"; read-only – callers copy it).
function ItemDevService.GetPreview(player: Player): any
	return previews[player]
end

function ItemDevService.Init()
	-- Registered everywhere; DevService only creates the RemoteFunction inside Studio.
	DevService.RegisterFunction("ItemInspect", handle)
end

function ItemDevService.Start()
	if not RunService:IsStudio() then
		return
	end
	Players.PlayerRemoving:Connect(function(player)
		previews[player] = nil
		lastBatch[player] = nil
	end)
end

return ItemDevService
