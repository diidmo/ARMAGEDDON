--!strict
--[[
	RateLimiter – token bucket per key (e.g. per Player).
	Each key may burst up to `capacity` requests, refilling at `refillPerSecond`.
	The clock is injectable for tests (defaults to os.clock).
]]

local RateLimiter = {}
RateLimiter.__index = RateLimiter

type Bucket = { tokens: number, updatedAt: number }

export type RateLimiter = typeof(setmetatable(
	{} :: {
		capacity: number,
		refillPerSecond: number,
		clock: () -> number,
		buckets: { [any]: Bucket },
	},
	RateLimiter
))

function RateLimiter.new(capacity: number, refillPerSecond: number, clock: (() -> number)?): RateLimiter
	assert(capacity > 0 and refillPerSecond >= 0, "invalid rate limiter settings")
	return setmetatable({
		capacity = capacity,
		refillPerSecond = refillPerSecond,
		clock = clock or os.clock,
		buckets = {},
	}, RateLimiter)
end

-- Returns true and consumes one token if the key is within its limit.
function RateLimiter.allow(self: RateLimiter, key: any): boolean
	local now = self.clock()
	local bucket = self.buckets[key]
	if not bucket then
		bucket = { tokens = self.capacity, updatedAt = now }
		self.buckets[key] = bucket
	end
	bucket.tokens = math.min(self.capacity, bucket.tokens + (now - bucket.updatedAt) * self.refillPerSecond)
	bucket.updatedAt = now
	if bucket.tokens < 1 then
		return false
	end
	bucket.tokens -= 1
	return true
end

-- Forget a key (e.g. when a player leaves) so buckets do not leak.
function RateLimiter.remove(self: RateLimiter, key: any)
	self.buckets[key] = nil
end

return RateLimiter
