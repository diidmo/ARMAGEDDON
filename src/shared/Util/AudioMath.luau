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

-- Effective 0..1 volume: master% × category% × base × duck (base and duck 0..1, clamped).
function AudioMath.effectiveVolume(masterPercent: number, categoryPercent: number, base: number, duck: number?): number
	local master = AudioMath.clampPercent(masterPercent) / 100
	local category = AudioMath.clampPercent(categoryPercent) / 100
	if base ~= base then
		base = 0
	end
	local d = duck or 1
	if d ~= d then
		d = 1
	end
	return master * category * math.clamp(base, 0, 1) * math.clamp(d, 0, 1)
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
	frame play once or a few times, not dozens). Second result: "RateLimited" or
	"ConcurrencyLimited" when refused (M9.1 diagnostics).
]]
function AudioMath.tryPlay(
	limiter: Limiter,
	key: string,
	now: number,
	duration: number,
	maxConcurrent: number,
	minInterval: number
): (boolean, string?)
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
	if now - entry.lastStart < minInterval then
		return false, "RateLimited"
	end
	if #entry.ends >= math.max(0, maxConcurrent) then
		return false, "ConcurrencyLimited"
	end
	entry.lastStart = now
	table.insert(entry.ends, now + math.max(0, duration))
	return true, nil
end

-- Linear crossfade weights (outgoing, incoming) at `elapsed` of a `duration` crossfade.
function AudioMath.crossfade(elapsed: number, duration: number): (number, number)
	if duration <= 0 then
		return 0, 1
	end
	local t = math.clamp(elapsed / duration, 0, 1)
	return 1 - t, t
end

-- Priorities (M9.1) --------------------------------------------------------------------------

local RANKS = { Low = 1, Normal = 2, High = 3, Critical = 4 }

-- Low 1, Normal 2, High 3, Critical 4 (unknown -> Normal).
function AudioMath.priorityRank(priority: string?): number
	return RANKS[priority or "Normal"] or 2
end

export type Slot = { busy: boolean, rank: number, startedAt: number }

--[[
	Picks a pool slot for a sound of `rank`. Returns (index, evicted):
	  1. a free slot, if fewer than `maxForRank` slots are busy with this rank (or lower) –
	     Low sounds cannot occupy the whole pool;
	  2. otherwise, when the pool has no free slot (or the rank's share is used up), a busy slot
	     with a strictly LOWER rank is evicted (interrupted): the lowest rank first, then the oldest;
	  3. otherwise nil (the request is rejected: "PoolUnavailable").
	Equal or higher priority sounds are never interrupted.
]]
function AudioMath.chooseSlot(slots: { Slot }, rank: number, maxForRank: number?): (number?, boolean)
	local busyAtOrBelow = 0
	local freeIndex: number? = nil
	for index, slot in slots do
		if slot.busy then
			if slot.rank <= rank then
				busyAtOrBelow += 1
			end
		elseif not freeIndex then
			freeIndex = index
		end
	end
	if freeIndex and busyAtOrBelow < (maxForRank or math.huge) then
		return freeIndex, false
	end
	local victim: number? = nil
	for index, slot in slots do
		if slot.busy and slot.rank < rank then
			local best = if victim then slots[victim] else nil
			if not best or slot.rank < best.rank or (slot.rank == best.rank and slot.startedAt < best.startedAt) then
				victim = index
			end
		end
	end
	if victim then
		return victim, true
	end
	return nil, false
end

-- Ducking (M9.1) -----------------------------------------------------------------------------

export type DuckRequest = {
	targets: { [string]: number }, -- bus -> multiplier while ducked
	startAt: number,
	holdUntil: number,
	fadeIn: number,
	restore: number,
}
export type Ducker = { requests: { DuckRequest } }

function AudioMath.newDucker(): Ducker
	return { requests = {} }
end

-- Adds a duck request: fade to the targets over fadeIn, hold until startAt + hold, restore.
function AudioMath.addDuck(
	ducker: Ducker,
	targets: { [string]: number },
	startAt: number,
	hold: number,
	fadeIn: number,
	restore: number
): DuckRequest
	local request = {
		targets = targets,
		startAt = startAt,
		holdUntil = startAt + math.max(0, hold),
		fadeIn = math.max(0, fadeIn),
		restore = math.max(0, restore),
	}
	table.insert(ducker.requests, request)
	return request
end

local function envelope(request: DuckRequest, target: number, now: number): number
	target = math.clamp(target, 0, 1)
	if now < request.startAt then
		return 1
	end
	local depth
	if now < request.holdUntil then
		depth = if request.fadeIn > 0 then math.clamp((now - request.startAt) / request.fadeIn, 0, 1) else 1
	else
		depth = if request.restore > 0 then 1 - math.clamp((now - request.holdUntil) / request.restore, 0, 1) else 0
	end
	return 1 - (1 - target) * depth
end

--[[
	Current multiplier for `bus` (1 = no ducking). Overlapping requests: the LOWEST multiplier
	wins (never multiplied together, so two ducks cannot silence a bus). Finished requests are
	removed, so ducking can never stay stuck.
]]
function AudioMath.duckMultiplier(ducker: Ducker, bus: string, now: number): number
	local result = 1
	local index = 1
	while index <= #ducker.requests do
		local request = ducker.requests[index]
		if now >= request.holdUntil + request.restore then
			table.remove(ducker.requests, index)
		else
			local target = request.targets[bus]
			if target then
				result = math.min(result, envelope(request, target, now))
			end
			index += 1
		end
	end
	return result
end

-- Encounter reset / cleanup: removes every request at once.
function AudioMath.clearDucking(ducker: Ducker)
	table.clear(ducker.requests)
end

-- Delay so a sound starts at least `separation` seconds after `lastAt` (0 if already later).
function AudioMath.separationDelay(lastAt: number?, now: number, separation: number): number
	if not lastAt then
		return 0
	end
	return math.max(0, lastAt + separation - now)
end

-- Diagnostics (M9.1) -------------------------------------------------------------------------

export type LogEntry = {
	time: number,
	key: string,
	source: string,
	started: boolean,
	reason: string?, -- rejection reason when not started
	volume: number,
	interrupted: boolean,
	completed: boolean,
}
export type Log = { capacity: number, entries: { LogEntry }, counts: { [string]: number } }

function AudioMath.newLog(capacity: number): Log
	return { capacity = math.max(1, capacity), entries = {}, counts = {} }
end

-- Records a request; counts["Started"] or counts[reason]. Keeps the newest `capacity` entries.
function AudioMath.logRequest(
	log: Log,
	time: number,
	key: string,
	source: string,
	started: boolean,
	reason: string?,
	volume: number
): LogEntry
	local entry: LogEntry = {
		time = time,
		key = key,
		source = source,
		started = started,
		reason = if started then nil else (reason or "Unknown"),
		volume = volume,
		interrupted = false,
		completed = false,
	}
	local bucket = if started then "Started" else entry.reason :: string
	log.counts[bucket] = (log.counts[bucket] or 0) + 1
	table.insert(log.entries, entry)
	if #log.entries > log.capacity then
		table.remove(log.entries, 1)
	end
	return entry
end

-- Marks a started entry as interrupted (evicted / stopped) or completed (finished normally).
function AudioMath.finishEntry(log: Log, entry: LogEntry, interrupted: boolean)
	if not entry.started or entry.interrupted or entry.completed then
		return
	end
	if interrupted then
		entry.interrupted = true
		log.counts.Interrupted = (log.counts.Interrupted or 0) + 1
	else
		entry.completed = true
		log.counts.Completed = (log.counts.Completed or 0) + 1
	end
end

-- Rejection reasons used by AudioController (documented in TECHNICAL_DESIGN.md).
AudioMath.Reasons = table.freeze({
	MissingAsset = "MissingAsset",
	NotLoaded = "NotLoaded",
	Muted = "Muted",
	RateLimited = "RateLimited",
	ConcurrencyLimited = "ConcurrencyLimited",
	InvalidPosition = "InvalidPosition",
	PoolUnavailable = "PoolUnavailable",
	EncounterCleanup = "EncounterCleanup",
	UnknownSound = "UnknownSound",
})

-- True when a Sound with this name, directly under a character part with this name, is one of
-- Roblox's default character sounds (Config/Audio.DefaultCharacterSounds).
function AudioMath.isDefaultCharacterSound(
	soundName: string,
	parentName: string,
	spec: { Names: { string }, Parents: { string } }
): boolean
	return table.find(spec.Names, soundName) ~= nil and table.find(spec.Parents, parentName) ~= nil
end

return AudioMath
