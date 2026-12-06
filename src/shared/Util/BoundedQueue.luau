--!strict
--[[
	BoundedQueue – FIFO with a hard size cap and per-flush batch limit (M10).
	Used for cosmetic server → client traffic (damage numbers): at most `maxBatch` entries are
	sent per frame, the rest wait for the next frame, and when more than `capacity` entries are
	waiting new ones are dropped (counted). Cosmetic floods can therefore never grow without
	bound or crowd out essential reliable events. Pure Luau; unit-tested.
]]

export type Queue = { items: { any }, head: number, capacity: number, dropped: number }

local BoundedQueue = {}

function BoundedQueue.new(capacity: number): Queue
	return { items = {}, head = 1, capacity = math.max(1, capacity), dropped = 0 }
end

function BoundedQueue.size(queue: Queue): number
	return #queue.items - queue.head + 1
end

-- Returns false (and counts a drop) when the queue is full.
function BoundedQueue.push(queue: Queue, item: any): boolean
	if BoundedQueue.size(queue) >= queue.capacity then
		queue.dropped += 1
		return false
	end
	table.insert(queue.items, item)
	return true
end

-- Removes and returns up to maxBatch of the oldest entries (empty table if none).
function BoundedQueue.take(queue: Queue, maxBatch: number): { any }
	local batch = {}
	local items = queue.items
	local last = math.min(#items, queue.head + math.max(0, maxBatch) - 1)
	for index = queue.head, last do
		table.insert(batch, items[index])
	end
	queue.head = last + 1
	if queue.head > #items then
		table.clear(items)
		queue.head = 1
	elseif queue.head > 256 then
		-- reclaim the consumed prefix occasionally
		local rest = table.move(items, queue.head, #items, 1, {})
		queue.items = rest
		queue.head = 1
	end
	return batch
end

return BoundedQueue
