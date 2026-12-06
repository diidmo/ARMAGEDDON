--!strict
--[[
	Rng – random sources for item generation (P2.1). Pure Luau, unit-tested.

	A source has int(lo, hi) (inclusive whole numbers) and number() ([0, 1)).
	  Rng.seeded(seed)       deterministic Park–Miller generator – tests and reproducible runs
	  Rng.fromRandom(random) wraps a Roblox Random object – the server's live generator
	Clients never provide a source or a seed: generation only runs on the server.
]]

export type Source = {
	int: (lo: number, hi: number) -> number,
	number: () -> number,
}

local MODULUS = 2147483647
local MULTIPLIER = 16807

local Rng = {}

function Rng.seeded(seed: number): Source
	local state = math.floor(math.abs(seed)) % MODULUS
	if state == 0 then
		state = 1
	end
	local function raw(): number
		state = (state * MULTIPLIER) % MODULUS -- < 2^53, exact in doubles
		return state
	end
	local function number(): number
		return (raw() - 1) / (MODULUS - 1)
	end
	return {
		number = number,
		int = function(lo: number, hi: number): number
			if hi <= lo then
				return lo
			end
			return lo + math.min(hi - lo, math.floor(number() * (hi - lo + 1)))
		end,
	}
end

function Rng.fromRandom(random: any): Source
	return {
		number = function(): number
			return random:NextNumber()
		end,
		int = function(lo: number, hi: number): number
			if hi <= lo then
				return lo
			end
			return random:NextInteger(lo, hi)
		end,
	}
end

-- Index chosen with probability weight / total. Returns nil when no weight is positive.
function Rng.weightedIndex(source: Source, weights: { number }): number?
	local total = 0
	for _, weight in weights do
		if weight > 0 then
			total += weight
		end
	end
	if total <= 0 then
		return nil
	end
	local pick = source.number() * total
	local last: number? = nil
	for index, weight in weights do
		if weight > 0 then
			last = index
			if pick < weight then
				return index
			end
			pick -= weight
		end
	end
	return last -- floating-point edge
end

return Rng
