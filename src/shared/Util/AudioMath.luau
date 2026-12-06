--!strict
--[[
	AudioMath – pure audio rules (M9): volume math, per-sound concurrency/interval limits and
	music crossfade. No Roblox APIs; unit-tested with Lune and used by AudioController.
]]

local AudioMath = {}

-- Percent (any number) -> 0..100 integer.
function AudioMath.clampPercent(percent: number): number
	if percent ~= percent then -- NaN
		return 0
	end
	return math.clamp(math.floor(percent + 0.5), 0, 100)
end

-- Effective 0..1 volume: master% × category% × base (base 0..1, clamped).
function AudioMath.effectiveVolume(masterPercent: number, categoryPercent: number, base: number): number
	local master = AudioMath.clampPercent(masterPercent) / 100
	local category = AudioMath.clampPercent(categoryPercent) / 100
	if base ~= base then
		base = 0
	end
	return master * category * math.clamp(base, 0, 1)
end

-- Steps a percent value by delta and clamps it.
function AudioMath.step(percent: number, delta: number): number
	return AudioMath.clampPercent(percent + delta)
end

export type Limiter = { [string]: { lastStart: number, ends: { number } } }

function AudioMath.newLimiter(): Limiter
	return {}
end

--[[
	Returns true (and records the play) if sound `key` may start at `now`: fewer than
	maxConcurrent instances still playing (each counts for `duration` seconds) and at least
	minInterval seconds since its last start. Used to throttle AoE hits (many impacts in one
	frame play once or a few times, not dozens).
]]
function AudioMath.tryPlay(
	limiter: Limiter,
	key: string,
	now: number,
	duration: number,
	maxConcurrent: number,
	minInterval: number
): boolean
	local entry = limiter[key]
	if not entry then
		entry = { lastStart = -math.huge, ends = {} }
		limiter[key] = entry
	end
	local index = 1
	while index <= #entry.ends do
		if entry.ends[index] <= now then
			table.remove(entry.ends, index)
		else
			index += 1
		end
	end
	if #entry.ends >= math.max(0, maxConcurrent) or now - entry.lastStart < minInterval then
		return false
	end
	entry.lastStart = now
	table.insert(entry.ends, now + math.max(0, duration))
	return true
end

-- Linear crossfade weights (outgoing, incoming) at `elapsed` of a `duration` crossfade.
function AudioMath.crossfade(elapsed: number, duration: number): (number, number)
	if duration <= 0 then
		return 0, 1
	end
	local t = math.clamp(elapsed / duration, 0, 1)
	return 1 - t, t
end

return AudioMath
