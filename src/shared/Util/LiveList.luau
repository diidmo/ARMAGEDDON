--!strict
--[[
	LiveList – an array of records that can be removed safely WHILE it is being iterated (M10).

	Problem it solves: a callback inside a simulation loop (e.g. a projectile hit that kills the
	boss) may remove OTHER records of the same list (boss death clears every enemy projectile).
	With swap-removal that corrupts the loop (skipped or doubled records, indexing nil).

	Rules:
	  - kill(list, item) marks the record dead at once (counted, never processed again) and
	    returns true only the first time (so "ended" events fire exactly once);
	  - while an iteration is open (beginIteration … endIteration), dead records stay in the
	    array and are removed by endIteration; outside an iteration they are removed at once.
	Pure Luau (no Roblox APIs); unit-tested.
]]

export type Item = { alive: boolean }
export type List<T> = { items: { T }, aliveCount: number, iterating: number }

local LiveList = {}

function LiveList.new<T>(): List<T>
	return { items = {}, aliveCount = 0, iterating = 0 }
end

function LiveList.add<T>(list: List<T>, item: T)
	local record = item :: any
	record.alive = true
	table.insert(list.items, item)
	list.aliveCount += 1
end

-- Removes dead records, keeping the order of the living ones.
function LiveList.compact<T>(list: List<T>)
	local items = list.items
	local write = 0
	for read = 1, #items do
		local item = items[read]
		if (item :: any).alive then
			write += 1
			items[write] = item
		end
	end
	for index = #items, write + 1, -1 do
		items[index] = nil
	end
end

-- Marks a record dead. Returns false if it was already dead (callers skip their side effects).
function LiveList.kill<T>(list: List<T>, item: T): boolean
	local record = item :: any
	if not record.alive then
		return false
	end
	record.alive = false
	list.aliveCount = math.max(0, list.aliveCount - 1)
	if list.iterating == 0 then
		LiveList.compact(list)
	end
	return true
end

function LiveList.beginIteration<T>(list: List<T>)
	list.iterating += 1
end

function LiveList.endIteration<T>(list: List<T>)
	list.iterating = math.max(0, list.iterating - 1)
	if list.iterating == 0 then
		LiveList.compact(list)
	end
end

return LiveList
