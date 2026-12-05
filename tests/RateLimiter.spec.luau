--!strict
local RateLimiter = require("../src/shared/Util/RateLimiter")

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue

	local function fakeClock()
		local time = 0
		return function()
			return time
		end, function(seconds: number)
			time += seconds
		end
	end

	t:test("allows a burst up to capacity, then blocks", function()
		local clock = fakeClock()
		local limiter = RateLimiter.new(6, 6, clock)
		for _ = 1, 6 do
			expectTrue(limiter:allow("p"))
		end
		expectEqual(limiter:allow("p"), false)
	end)

	t:test("refills over time", function()
		local clock, advance = fakeClock()
		local limiter = RateLimiter.new(6, 6, clock)
		for _ = 1, 6 do
			limiter:allow("p")
		end
		advance(0.5) -- 3 tokens back
		expectTrue(limiter:allow("p"))
		expectTrue(limiter:allow("p"))
		expectTrue(limiter:allow("p"))
		expectEqual(limiter:allow("p"), false)
	end)

	t:test("sustained spam is capped at the refill rate", function()
		local clock, advance = fakeClock()
		local limiter = RateLimiter.new(6, 6, clock)
		local allowed = 0
		for _ = 1, 10000 do -- 1000 requests per second for 10 seconds
			if limiter:allow("p") then
				allowed += 1
			end
			advance(0.001)
		end
		expectTrue(allowed <= 6 + 60 + 1, "allowed " .. allowed)
	end)

	t:test("keys are independent and can be removed", function()
		local clock = fakeClock()
		local limiter = RateLimiter.new(1, 1, clock)
		expectTrue(limiter:allow("a"))
		expectTrue(limiter:allow("b"))
		expectEqual(limiter:allow("a"), false)
		limiter:remove("a")
		expectTrue(limiter:allow("a"), "fresh bucket after remove")
	end)
end
