--!strict
--[[
	ItemNames – readable item names (P2.1). Pure Luau, unit-tested.
	  Normal: the base name.
	  Magic:  "<prefix name> <base name> <suffix name>" from the affix families
	          (e.g. "Heavy Rusted Sword of Skill"); derived, not stored.
	  Rare:   two random words (Config/Items/Items.RareNames), stored on the item.
	  Unique: the predefined unique name; derived, not stored.
]]

local ItemNames = {}

function ItemNames.rareName(config: any, class: string, rng: any): string
	local first = config.RareNames.First
	local secondList = config.RareNames.Second[class] or config.RareNames.Second.Weapon
	return first[rng.int(1, #first)] .. " " .. secondList[rng.int(1, #secondList)]
end

function ItemNames.displayName(db: any, item: any): string
	local base = db.bases[item.baseId]
	local baseName = if base then base.name else "Unknown Item"
	if item.rarity == "Unique" then
		local unique = db.uniques[item.uniqueId]
		return if unique then unique.name else baseName
	elseif item.rarity == "Rare" then
		return item.name or baseName
	elseif item.rarity == "Magic" then
		local name = baseName
		local prefix = item.prefixes[1] and db.affixes[item.prefixes[1].id]
		local suffix = item.suffixes[1] and db.affixes[item.suffixes[1].id]
		if prefix then
			name = prefix.name .. " " .. name
		end
		if suffix then
			name = name .. " " .. suffix.name
		end
		return name
	end
	return baseName
end

return ItemNames
