--!strict
--[[
	ItemDevRequest – validation of Studio Item Inspector requests (P2.1). Pure Luau,
	unit-tested. The Inspector's RemoteFunction exists only in Studio (ItemDevService); even
	there every request is a small table checked here before anything is generated.

	Request: { action, itemLevel?, category?, typeId?, baseId?, rarity?, quality?, count? }
	  action  "Generate" | "Batch" | "Validate" | "RoundTrip" | "Clear"
	The client never sends item data, ids, affixes, tiers or rolls: Validate / RoundTrip act on
	the item the server generated for that player.
]]

local ItemDevRequest = {}

ItemDevRequest.Actions =
	table.freeze({ Generate = true, Batch = true, Validate = true, RoundTrip = true, Clear = true })

local ALLOWED_FIELDS = {
	action = true,
	itemLevel = true,
	category = true,
	typeId = true,
	baseId = true,
	rarity = true,
	quality = true,
	count = true,
}

local function isWholeIn(value: any, low: number, high: number): boolean
	return type(value) == "number" and value == value and value % 1 == 0 and value >= low and value <= high
end

local function optionalId(value: any, maxLength: number): boolean
	return value == nil or (type(value) == "string" and #value >= 1 and #value <= maxLength)
end

-- Returns a normalized copy or (nil, reason).
function ItemDevRequest.validate(db: any, request: any): (any?, string?)
	local config = db.config
	if type(request) ~= "table" then
		return nil, "request must be a table"
	end
	local fields = 0
	for key in request do
		fields += 1
		if type(key) ~= "string" or not ALLOWED_FIELDS[key] then
			return nil, "unknown field"
		end
	end
	if fields > 8 then
		return nil, "too many fields"
	end
	local action = request.action
	if type(action) ~= "string" or not ItemDevRequest.Actions[action] then
		return nil, "unknown action"
	end
	if action ~= "Generate" and action ~= "Batch" then
		return { action = action }, nil
	end
	if not isWholeIn(request.itemLevel, config.MinItemLevel, config.MaxItemLevel) then
		return nil, "item level must be a whole number 1-255"
	end
	local quality = request.quality or 0
	if not isWholeIn(quality, config.Quality.Min, config.Quality.Max) then
		return nil, "quality must be a whole number 0-20"
	end
	if not optionalId(request.category, 32) or (request.category and not config.Categories[request.category]) then
		return nil, "unknown category"
	end
	if not optionalId(request.typeId, 32) or (request.typeId and not config.Types[request.typeId]) then
		return nil, "unknown equipment type"
	end
	if
		not optionalId(request.baseId, config.MaxIdLengthDefinition)
		or (request.baseId and not db.bases[request.baseId])
	then
		return nil, "unknown base"
	end
	if
		request.rarity ~= nil
		and (type(request.rarity) ~= "string" or table.find(config.Rarities, request.rarity) == nil)
	then
		return nil, "unknown rarity"
	end
	local count = 1
	if action == "Batch" then
		if not isWholeIn(request.count, 1, config.MaxBatch) then
			return nil, "batch count must be 1-" .. config.MaxBatch
		end
		count = request.count
	end
	return {
		action = action,
		itemLevel = request.itemLevel,
		quality = quality,
		category = request.category,
		typeId = request.typeId,
		baseId = request.baseId,
		rarity = request.rarity,
		count = count,
	},
		nil
end

return ItemDevRequest
