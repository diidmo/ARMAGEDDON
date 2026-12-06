--!strict
-- The string require is the Lune (unit test) path; Roblox always takes the script branch.
--# selene: allow(incorrect_standard_library_use)
--[[
	InventoryView – pure presentation logic for the inventory window (P2.2). Unit-tested.
	The client builds Instances from these plain results; nothing here touches Roblox.

	- tooltip(db, item, opts)        ordered tooltip lines { kind, text }; requirements the
	                                 character does not meet get kind "reqBad" (shown red);
	                                 opts.advanced adds prefix/suffix, tier, value, range,
	                                 scope, hybrid group, tags and Active/Display/Reserved status
	- matches(db, item, query, cat)  search (name, base, category, rarity, modifier text) +
	                                 category filter; filtering never moves items
	- compareTargets(...)            which equipped slots a candidate is compared against
	                                 (rings: both ring slots separately; a two-hander: main
	                                 hand + the off-hand it would displace, together)
	- compare(db, candidate, olds)   stat differences (candidate − replaced items)
	- dropAllowed(...)               client preview of a drop: runs the same Loadout
	                                 transaction on a throwaway copy (the server decides)
]]

local ItemCalc = if script then require(script.Parent.Parent.Items.ItemCalc) else require("../Items/ItemCalc")
local ItemNames = if script then require(script.Parent.Parent.Items.ItemNames) else require("../Items/ItemNames")
local ItemPresent = if script then require(script.Parent.Parent.Items.ItemPresent) else require("../Items/ItemPresent")
local EquipmentStats = if script then require(script.Parent.EquipmentStats) else require("./EquipmentStats")
local Loadout = if script then require(script.Parent.Loadout) else require("./Loadout")

local InventoryView = {}

export type Line = { kind: string, text: string }

export type TooltipOpts = {
	level: number, -- character level
	attributes: { [string]: number }, -- TOTAL strength / dexterity / intelligence
	advanced: boolean?,
	inactive: boolean?, -- equipped but its requirements are no longer met
}

local STATUS_TEXT =
	{ Active = "active", Display = "display only", Reserved = "RESERVED – no effect yet", Local = "local" }

local function advancedLine(db: any, entry: any, def: any, kindLabel: string): string
	local scopes, statuses = {}, {}
	for _, roll in def.stats do
		if not table.find(scopes, roll.scope) then
			table.insert(scopes, roll.scope)
		end
		local status = STATUS_TEXT[EquipmentStats.status(roll.stat, roll.scope)]
		if not table.find(statuses, status) then
			table.insert(statuses, status)
		end
	end
	local parts = { kindLabel }
	if entry.tier then
		table.insert(parts, "T" .. entry.tier)
	end
	local values = {}
	for index, value in entry.values or {} do
		local roll = def.stats[index]
		local shown = if roll
				and db.stats.Defs[roll.stat]
				and db.stats.Defs[roll.stat].display == "percent"
			then value * 100
			else value
		table.insert(values, ItemPresent.formatNumber(shown))
	end
	table.insert(parts, "value " .. table.concat(values, "/") .. " " .. (entry.range or ""))
	table.insert(parts, table.concat(scopes, "+"))
	if #def.stats > 1 then
		table.insert(parts, "hybrid")
	end
	if def.group then
		table.insert(parts, "group " .. def.group)
	end
	if def.modTags and #def.modTags > 0 then
		table.insert(parts, "tags " .. table.concat(def.modTags, ", "))
	end
	table.insert(parts, table.concat(statuses, ", "))
	return "    " .. table.concat(parts, " · ")
end

local function isReserved(def: any): boolean
	for _, roll in def.stats do
		if EquipmentStats.status(roll.stat, roll.scope) == "Reserved" then
			return true
		end
	end
	return false
end

function InventoryView.tooltip(db: any, item: any, opts: TooltipOpts): { Line }
	local view = ItemPresent.present(db, item)
	local base = db.bases[item.baseId]
	local lines: { Line } = {}
	local function add(kind: string, text: string)
		table.insert(lines, { kind = kind, text = text })
	end
	add("name", view.name)
	if view.name ~= view.baseName then
		add("base", view.baseName)
	end
	add(
		"meta",
		string.format(
			"%s%s · %s",
			view.rarity,
			if view.uniqueTier then " (Unique T" .. view.uniqueTier .. ")" else "",
			base.type
		)
	)
	if opts.inactive then
		add("reqBad", "Inactive: requirements not met – grants no stats")
	end
	add("divider", "")
	if view.quality and view.quality > 0 then
		add("prop", string.format("Quality: +%d%%", view.quality))
	end
	for _, text in view.properties do
		add("prop", text)
	end
	add("prop", "Item Level: " .. view.itemLevel)
	local req = view.requirements
	local reqParts = { { "Level", req.level, opts.level } }
	for _, entry in
		{
			{ "Str", req.str, opts.attributes.strength or 0 },
			{ "Dex", req.dex, opts.attributes.dexterity or 0 },
			{ "Int", req.int, opts.attributes.intelligence or 0 },
		}
	do
		if entry[2] > 0 then
			table.insert(reqParts, entry)
		end
	end
	for _, entry in reqParts do
		local label, need, have = entry[1], entry[2], entry[3]
		add(if have >= need then "req" else "reqBad", string.format("Requires %s %d", label, need))
	end

	local function mods(list: { any }, rolls: { any }?, lookup: (string) -> any?, kind: string, label: string)
		if #list == 0 then
			return
		end
		add("divider", "")
		for index, entry in list do
			local def = lookup(entry.id)
			local reserved = def ~= nil and isReserved(def)
			add(
				if reserved then "reserved" else kind,
				entry.text .. (if reserved and opts.advanced then "  ◇" else "")
			)
			if opts.advanced and def then
				local withValues = table.clone(entry)
				withValues.values = rolls and rolls[index] and rolls[index].values or nil
				add("advanced", advancedLine(db, withValues, def, label))
			end
		end
	end
	mods(view.implicits, item.implicits, function(id)
		return base.implicitById[id]
	end, "implicit", "Implicit")
	local unique = item.uniqueId and db.uniques[item.uniqueId]
	mods(view.uniqueMods, item.uniqueMods, function(id)
		return unique and unique.modById[id]
	end, "unique", "Unique")
	mods(view.prefixes, item.prefixes, function(id)
		return db.affixes[id]
	end, "mod", "Prefix")
	mods(view.suffixes, item.suffixes, function(id)
		return db.affixes[id]
	end, "mod", "Suffix")
	if view.flavour then
		add("divider", "")
		add("flavour", view.flavour)
	end
	if opts.advanced then
		add("divider", "")
		add("advanced", "◇ = reserved modifier (no gameplay effect in this version)")
	end
	return lines
end

-- Case-insensitive plain-text search + optional category filter.
function InventoryView.matches(db: any, item: any, query: string?, category: string?): boolean
	local base = db.bases[item.baseId]
	if not base then
		return false
	end
	if category and category ~= "" and category ~= "All" and base.category ~= category then
		return false
	end
	local needle = string.lower(query or "")
	needle = string.gsub(needle, "^%s+", "")
	needle = string.gsub(needle, "%s+$", "")
	if needle == "" then
		return true
	end
	local haystack = { ItemNames.displayName(db, item), base.name, base.type, base.category, item.rarity }
	local view = ItemPresent.present(db, item)
	for _, key in { "implicits", "prefixes", "suffixes", "uniqueMods" } do
		for _, entry in view[key] do
			table.insert(haystack, entry.text)
		end
	end
	for _, text in haystack do
		if string.find(string.lower(text), needle, 1, true) then
			return true
		end
	end
	return false
end

--[[
	Comparison targets for `item` given the current equipment. Returns a list of
	{ label, slots = { slot... } } – each entry is compared separately; the slots inside one
	entry are replaced together.
]]
function InventoryView.compareTargets(db: any, items: any, equipment: { [string]: any }, item: any): { any }
	local base = db.bases[item.baseId]
	local typeDef = base and items.Types[base.type]
	if not typeDef then
		return {}
	end
	if typeDef.category == "Ring" then
		return { { label = "Ring 1", slots = { "Ring1" } }, { label = "Ring 2", slots = { "Ring2" } } }
	end
	if typeDef.category == "TwoHandWeapon" then
		local slots = { "MainHand" }
		local offHand = equipment.OffHand
		if offHand then
			local offBase = db.bases[offHand.baseId]
			local allowed = typeDef.offHandAllowed or {}
			if not (offBase and table.find(allowed, offBase.type)) then
				table.insert(slots, "OffHand") -- displaced by the two-hander
			end
		end
		return { { label = if #slots > 1 then "Main Hand + Off Hand" else "Main Hand", slots = slots } }
	end
	local slot = typeDef.slots[1]
	return { { label = slot, slots = { slot } } }
end

local function statTotals(db: any, list: { any }): { [string]: number }
	local totals: { [string]: number } = {}
	local function put(key: string, value: number?)
		if value and value ~= 0 then
			totals[key] = (totals[key] or 0) + value
		end
	end
	for _, item in list do
		local calc = ItemCalc.compute(db, item)
		put("#totalDps", calc.totalDps)
		put("#physicalDps", calc.physicalDps)
		put("#elementalDps", calc.elementalDps)
		put("#armour", calc.armour)
		put("#evasion", calc.evasion)
		put("#blockChance", calc.blockChance)
		for _, mod in calc.globalList do
			local op = if mod.op == "reduced" then "increased" elseif mod.op == "less" then "more" else mod.op
			local sign = if mod.op == "reduced" or mod.op == "less" then -1 else 1
			put(mod.stat .. "|" .. op, sign * mod.value)
		end
	end
	return totals
end

local LOCAL_LABELS = {
	["#totalDps"] = "Total DPS",
	["#physicalDps"] = "Physical DPS",
	["#elementalDps"] = "Elemental DPS",
	["#armour"] = "Armour",
	["#evasion"] = "Evasion Rating",
	["#blockChance"] = "Chance to Block",
}

local function formatDelta(db: any, key: string, delta: number): string
	local sign = if delta > 0 then "+" else "−"
	local magnitude = math.abs(delta)
	if LOCAL_LABELS[key] then
		local suffix = if key == "#blockChance" then "%" else ""
		return string.format("%s%s%s %s", sign, ItemPresent.formatNumber(magnitude), suffix, LOCAL_LABELS[key])
	end
	local stat, op = string.match(key, "^(.-)|(.+)$")
	local def = db.stats.Defs[stat or ""]
	local label = if def then def.label else tostring(stat)
	if op == "increased" or op == "more" then
		return string.format("%s%s%% %s %s", sign, ItemPresent.formatNumber(magnitude * 100), op, label)
	end
	if def and def.display == "percent" then
		return string.format("%s%s%% %s", sign, ItemPresent.formatNumber(magnitude * 100), label)
	elseif def and def.display == "points" then
		return string.format("%s%s%% %s", sign, ItemPresent.formatNumber(magnitude), label)
	end
	return string.format("%s%s %s", sign, ItemPresent.formatNumber(magnitude), label)
end

--[[
	Stat differences if `candidate` replaced `olds` (equipped items, may be empty). Returns an
	ordered list { text, better: boolean } (green when better, red when worse); unchanged stats
	are omitted. Weapon DPS stays weapon DPS – it is never turned into spell damage.
]]
function InventoryView.compare(db: any, candidate: any, olds: { any }): { { text: string, better: boolean } }
	local new = statTotals(db, { candidate })
	local old = statTotals(db, olds)
	local keys = {}
	for key in new do
		table.insert(keys, key)
	end
	for key in old do
		if new[key] == nil then
			table.insert(keys, key)
		end
	end
	table.sort(keys, function(a, b)
		local la, lb = LOCAL_LABELS[a] ~= nil, LOCAL_LABELS[b] ~= nil
		if la ~= lb then
			return la
		end
		return a < b
	end)
	local out = {}
	for _, key in keys do
		local delta = (new[key] or 0) - (old[key] or 0)
		if math.abs(delta) > 1e-9 then
			table.insert(out, { text = formatDelta(db, key, delta), better = delta > 0 })
		end
	end
	return out
end

local function copyState(state: Loadout.State): Loadout.State
	return {
		inventory = { capacity = state.inventory.capacity, slots = table.clone(state.inventory.slots) },
		equipment = table.clone(state.equipment),
		revision = state.revision,
	}
end

--[[
	Client-side drop preview (highlight valid / invalid targets). `from` / `to` are
	{ kind = "inventory", index } or { kind = "equipment", slot }. Returns (ok, reason).
	Runs the real Loadout transaction on a throwaway copy – the server repeats it with its
	own state and is the only authority.
]]
function InventoryView.dropAllowed(state: Loadout.State, ctx: Loadout.Context, from: any, to: any): (boolean, string?)
	local copy = copyState(state)
	local result
	if from.kind == "inventory" and to.kind == "inventory" then
		result = Loadout.moveInventory(copy, from.index, to.index)
	elseif from.kind == "inventory" and to.kind == "equipment" then
		result = Loadout.equip(copy, ctx, from.index, to.slot)
	elseif from.kind == "equipment" and to.kind == "inventory" then
		result = Loadout.unequip(copy, ctx, from.slot, to.index)
	elseif from.kind == "equipment" and to.kind == "equipment" then
		result = Loadout.swapEquipment(copy, ctx, from.slot, to.slot)
	else
		return false, "InvalidSlot"
	end
	return result.ok, result.reason
end

return InventoryView
