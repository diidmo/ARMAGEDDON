--!strict
-- The string require is the Lune (unit test) path; Roblox always takes the script branch.
--# selene: allow(incorrect_standard_library_use)
--[[
	ItemBatch – generation statistics for the Studio Item Inspector (P2.1). Pure Luau,
	unit-tested. Aggregates counts only (no per-item UI, no per-item Output lines).

	Reports: rarity counts, affix tier frequencies (T1–T5), affix count distribution,
	prefix / suffix count distributions, invalid items, roll range violations, duplicate
	modifier group violations, serialization round-trip failures, exhausted pools, top bases.
]]

local ItemSerialize = if script then require(script.Parent.ItemSerialize) else require("./ItemSerialize")
local ItemValidate = if script then require(script.Parent.ItemValidate) else require("./ItemValidate")

export type Report = {
	total: number,
	failed: number,
	rarity: { [string]: number },
	tiers: { [number]: number },
	affixCounts: { [number]: number },
	prefixCounts: { [number]: number },
	suffixCounts: { [number]: number },
	invalid: number,
	rollViolations: number,
	duplicateGroups: number,
	capacityViolations: number,
	roundTripFailures: number,
	exhausted: number,
	bases: { [string]: number },
	firstProblem: string?,
}

local ItemBatch = {}

function ItemBatch.new(): Report
	return {
		total = 0,
		failed = 0,
		rarity = {},
		tiers = {},
		affixCounts = {},
		prefixCounts = {},
		suffixCounts = {},
		invalid = 0,
		rollViolations = 0,
		duplicateGroups = 0,
		capacityViolations = 0,
		roundTripFailures = 0,
		exhausted = 0,
		bases = {},
	}
end

local function bump(map: { [any]: number }, key: any)
	map[key] = (map[key] or 0) + 1
end

function ItemBatch.record(report: Report, db: any, item: any?, info: any?)
	if not item then
		report.failed += 1
		return
	end
	report.total += 1
	bump(report.rarity, item.rarity)
	bump(report.bases, item.baseId)
	bump(report.prefixCounts, #item.prefixes)
	bump(report.suffixCounts, #item.suffixes)
	bump(report.affixCounts, #item.prefixes + #item.suffixes)
	for _, key in { "prefixes", "suffixes" } do
		for _, entry in item[key] do
			local affix = db.affixes[entry.id]
			if affix then
				bump(report.tiers, affix.tier)
			end
		end
	end
	if info and info.exhausted then
		report.exhausted += 1
	end
	local ok, problems = ItemValidate.validate(db, item)
	if not ok then
		report.invalid += 1
		report.firstProblem = report.firstProblem or problems[1].message
		for _, problem in problems do
			if problem.code == "RollRange" or problem.code == "RollPrecision" then
				report.rollViolations += 1
			elseif problem.code == "DuplicateGroup" or problem.code == "Conflict" then
				report.duplicateGroups += 1
			elseif problem.code == "Capacity" then
				report.capacityViolations += 1
			end
		end
	end
	local restored = ItemSerialize.deserialize(db, ItemSerialize.serialize(item))
	if not restored or not ItemSerialize.equal(restored, item) then
		report.roundTripFailures += 1
	end
end

local function distribution(map: { [number]: number }, total: number): string
	local keys = {}
	for key in map do
		table.insert(keys, key)
	end
	table.sort(keys)
	local parts = {}
	for _, key in keys do
		table.insert(parts, string.format("%d: %d (%.1f%%)", key, map[key], map[key] / math.max(1, total) * 100))
	end
	return if #parts > 0 then table.concat(parts, ", ") else "–"
end

-- Short summary lines (sent to the client and printed once).
function ItemBatch.summary(report: Report): { string }
	local lines = {}
	local rarityParts = {}
	for _, rarity in { "Normal", "Magic", "Rare", "Unique" } do
		if report.rarity[rarity] then
			table.insert(rarityParts, rarity .. " " .. report.rarity[rarity])
		end
	end
	table.insert(lines, string.format("Generated %d items (%d requests failed)", report.total, report.failed))
	table.insert(lines, "Rarity: " .. (if #rarityParts > 0 then table.concat(rarityParts, ", ") else "–"))
	local tierTotal = 0
	for _, count in report.tiers do
		tierTotal += count
	end
	local tierParts = {}
	for tier = 1, 5 do
		local count = report.tiers[tier] or 0
		table.insert(tierParts, string.format("T%d %d (%.1f%%)", tier, count, count / math.max(1, tierTotal) * 100))
	end
	table.insert(lines, "Affix tiers: " .. table.concat(tierParts, ", "))
	table.insert(lines, "Affix count: " .. distribution(report.affixCounts, report.total))
	table.insert(lines, "Prefixes: " .. distribution(report.prefixCounts, report.total))
	table.insert(lines, "Suffixes: " .. distribution(report.suffixCounts, report.total))
	table.insert(
		lines,
		string.format(
			"Invalid %d | roll range violations %d | duplicate group violations %d | capacity violations %d | round-trip failures %d | exhausted pools %d",
			report.invalid,
			report.rollViolations,
			report.duplicateGroups,
			report.capacityViolations,
			report.roundTripFailures,
			report.exhausted
		)
	)
	if report.firstProblem then
		table.insert(lines, "First problem: " .. report.firstProblem)
	end
	return lines
end

return ItemBatch
