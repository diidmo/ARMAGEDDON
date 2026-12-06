--!strict
--[[
	ItemService – server-authoritative item generation (P2.1 Item Foundation).

	Owns the validated item definition database, the server's item id source and the server's
	random generator. Only server code calls Generate(); there is NO production remote for item
	generation. Generated items are plain data (Items/ItemGen) – nothing is given to players,
	stored or equipped in P2.1 (inventory and equipment come in P2.2; drops in P2.3).

	Future loot tables, monster rarity, area modifiers and item rarity bonuses influence
	generation through params.context (ItemGen.GenerationContext).
]]

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ItemDb = require(ReplicatedStorage.Shared.Items.ItemDb)
local ItemGen = require(ReplicatedStorage.Shared.Items.ItemGen)
local ItemIds = require(ReplicatedStorage.Shared.Items.ItemIds)
local ItemValidate = require(ReplicatedStorage.Shared.Items.ItemValidate)
local Rng = require(ReplicatedStorage.Shared.Items.Rng)

local ItemService = {}

local db: ItemDb.Db? = nil
local ids: ItemIds.Source? = nil
local rng: Rng.Source? = nil

function ItemService.GetDb(): ItemDb.Db
	return db or ItemDb.default()
end

-- Generates one item. Returns (item, info) or (nil, reason). The item is validated before it
-- is returned; an invalid result (a definition bug) is never handed out.
function ItemService.Generate(params: { [string]: any }): (ItemGen.Item?, any)
	local database = ItemService.GetDb()
	local item, info = ItemGen.generate(database, params, rng :: Rng.Source, ids :: ItemIds.Source)
	if not item then
		return nil, info
	end
	local ok, problems = ItemValidate.validate(database, item)
	if not ok then
		warn("[ItemService] generated an invalid item: " .. problems[1].message)
		return nil, "generated item failed validation: " .. problems[1].message
	end
	return item, info
end

-- P2.2: a fresh unique instance id (e.g. for Studio grants that copy a preview item).
function ItemService.NewId(): string
	return (ids :: ItemIds.Source).next()
end

function ItemService.Init()
	db = ItemDb.default() -- errors here mean invalid definitions (also caught by CI tests)
	local token = string.sub(string.gsub(HttpService:GenerateGUID(false), "-", ""), 1, 12)
	ids = ItemIds.newSource(token)
	rng = Rng.fromRandom(Random.new())
	local database = db :: ItemDb.Db
	print(
		string.format(
			"[ItemService] %d bases, %d affix families (%d tiers), %d unique fixture(s)",
			#database.baseList,
			database.familyCount,
			#database.affixList,
			#database.uniqueList
		)
	)
end

return ItemService
