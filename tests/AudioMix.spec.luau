--!strict
-- M9.1 audio mixing: individual volumes, priorities, pool eviction, ducking, diagnostics.
local Audio = require("../src/shared/Config/Audio")
local AudioMath = require("../src/shared/Util/AudioMath")

local function near(a: number, b: number): boolean
	return math.abs(a - b) < 1e-6
end

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue

	-- Individual base volumes -------------------------------------------------------------

	t:test("base volumes match the owner's preliminary starting list", function()
		local expected = {
			HolyBoltCast = 0.35,
			HolyBoltImpact = 0.45,
			FoJBuildup = 0.55,
			FoJImpact = 0.85,
			CriticalHit = 0.60,
			Dodge = 0.40,
			LevelUp = 0.75,
			PlayerDamaged = 0.65,
			DemonAttack = 0.30,
			DemonDeath = 0.25,
			ImpFireballCast = 0.40,
			EnemyProjectileImpact = 0.45,
			BossDeath = 0.90,
			Victory = 0.95,
		}
		for key, volume in expected do
			expectTrue(near(Audio.Sounds[key].volume, volume), key)
		end
		expectTrue(near(Audio.Music.Normal.volume, 0.25), "Music.Normal")
		expectTrue(near(Audio.Music.Boss.volume, 0.30), "Music.Boss")
		expectTrue(near(Audio.Ambient.Lava.volume, 0.12), "Ambient.Lava")
		expectTrue(near(Audio.Ambient.Portals.volume, 0.10), "Ambient.Portals")
		for _, key in { "BossSlam", "BossCleave", "BossNova" } do
			expectTrue(near(Audio.Sounds[key].volume, 0.80), key .. " ≈ 0.80")
		end
		for _, key in { "UIClick", "UIOpen" } do
			expectTrue(math.abs(Audio.Sounds[key].volume - 0.20) <= 0.05, key .. " ≈ 0.20")
		end
	end)

	t:test("effective volume = master × category × base × duck", function()
		expectTrue(near(AudioMath.effectiveVolume(80, 80, 0.85), 0.8 * 0.8 * 0.85))
		expectTrue(near(AudioMath.effectiveVolume(80, 40, 0.95), 0.8 * 0.4 * 0.95), "Victory in Music")
		expectTrue(near(AudioMath.effectiveVolume(80, 40, 0.25, 0.25), 0.8 * 0.4 * 0.25 * 0.25), "ducked music")
		expectTrue(near(AudioMath.effectiveVolume(100, 100, 1, nil), 1), "duck defaults to 1")
		expectTrue(near(AudioMath.effectiveVolume(100, 100, 0.5, 0 / 0), 0.5), "NaN duck ignored")
		expectTrue(near(AudioMath.effectiveVolume(100, 100, 2, 2), 1), "clamped")
	end)

	t:test("muting: master 0 or category 0 silences every sound", function()
		for _, e in Audio.Sounds do
			expectEqual(AudioMath.effectiveVolume(0, 100, e.volume), 0)
			expectEqual(AudioMath.effectiveVolume(100, 0, e.volume), 0)
		end
	end)

	-- Priorities ---------------------------------------------------------------------------

	t:test("priority ranks ascend Low < Normal < High < Critical; unknown = Normal", function()
		expectEqual(AudioMath.priorityRank("Low"), 1)
		expectEqual(AudioMath.priorityRank("Normal"), 2)
		expectEqual(AudioMath.priorityRank("High"), 3)
		expectEqual(AudioMath.priorityRank("Critical"), 4)
		expectEqual(AudioMath.priorityRank(nil), 2)
		expectEqual(AudioMath.priorityRank("Bogus"), 2)
	end)

	t:test("every sound has a valid priority, rollOff profile and slot cap", function()
		local valid = {}
		for _, p in Audio.Priorities do
			valid[p] = true
			local cap = Audio.PriorityMaxSlots[p]
			expectTrue(cap ~= nil and cap >= 1 and cap <= Audio.PoolSize, p .. " cap")
		end
		for key, e in Audio.Sounds do
			expectTrue(valid[e.priority] == true, key .. " priority")
			local profile = Audio.RollOff[e.rollOff]
			expectTrue(profile ~= nil and profile.min > 0 and profile.max > profile.min, key .. " rollOff")
		end
	end)

	t:test("priority assignments follow the owner's tiers", function()
		local tiers = {
			Critical = { "Victory", "BossDeath", "PlayerDeath" },
			High = { "BossSlam", "BossCleave", "BossNova", "LevelUp", "FoJImpact", "PlayerDamaged" },
			Normal = { "HolyBoltCast", "HolyBoltImpact", "FoJBuildup", "Dodge", "ImpFireballCast" },
			Low = { "DemonAttack", "DemonDeath" },
		}
		for priority, keys in tiers do
			for _, key in keys do
				expectEqual(Audio.Sounds[key].priority, priority, key)
			end
		end
	end)

	t:test("rollOff: skill sounds full volume at camera-scale distances, boss reaches the arena", function()
		expectTrue(Audio.RollOff.Skill.min >= 30, "own skills clear")
		expectTrue(Audio.RollOff.Enemy.min < Audio.RollOff.Skill.min, "distant enemies quieter")
		expectTrue(Audio.RollOff.Boss.min >= 80, "boss attacks audible across the arena")
	end)

	-- Pool slot selection / eviction ------------------------------------------------------

	local function slots(spec: { { any } }): { AudioMath.Slot }
		local result = {}
		for _, s in spec do
			table.insert(result, { busy = s[1], rank = s[2], startedAt = s[3] })
		end
		return result
	end

	t:test("chooseSlot uses the first free slot", function()
		local index, evicted = AudioMath.chooseSlot(slots({ { true, 2, 0 }, { false, 0, 0 }, { false, 0, 0 } }), 2)
		expectEqual(index, 2)
		expectEqual(evicted, false)
	end)

	t:test("chooseSlot: Low cap keeps free slots for important sounds", function()
		local pool = slots({ { true, 1, 0 }, { true, 1, 1 }, { false, 0, 0 }, { false, 0, 0 } })
		local index = AudioMath.chooseSlot(pool, 1, 2)
		expectEqual(index, nil, "Low at its cap and nothing lower to evict")
		local high = AudioMath.chooseSlot(pool, 3, 4)
		expectEqual(high, 3, "High still gets a free slot")
	end)

	t:test("chooseSlot: full pool evicts the lowest priority first, then the oldest", function()
		local pool = slots({ { true, 2, 5 }, { true, 1, 3 }, { true, 1, 1 }, { true, 3, 0 } })
		local index, evicted = AudioMath.chooseSlot(pool, 4)
		expectEqual(index, 3)
		expectEqual(evicted, true)
	end)

	t:test("chooseSlot: a Critical sound interrupts a Low sound before an older High one", function()
		local pool = slots({ { true, 3, 0 }, { true, 1, 5 } })
		local index, evicted = AudioMath.chooseSlot(pool, 4)
		expectEqual(index, 2)
		expectEqual(evicted, true)
	end)

	t:test("chooseSlot: never evicts equal or higher priority (Low cannot interrupt High)", function()
		local pool = slots({ { true, 3, 0 }, { true, 3, 1 } })
		expectEqual(AudioMath.chooseSlot(pool, 1), nil, "Low vs High")
		expectEqual(AudioMath.chooseSlot(pool, 3), nil, "High vs High")
		local index = AudioMath.chooseSlot(pool, 4)
		expectEqual(index, 1, "Critical evicts the oldest High")
	end)

	-- Ducking ------------------------------------------------------------------------------

	t:test("Victory duck rule: music 0.25, fade-in 0.15 s, restore 0.8 s", function()
		local rule = Audio.Ducking.Victory
		expectTrue(near(rule.music, 0.25))
		expectTrue(near(rule.fadeIn, 0.15))
		expectTrue(near(rule.restore, 0.8))
		for key, r in Audio.Ducking do
			expectTrue(Audio.Sounds[key] ~= nil, key .. " is a sound")
			for _, v in { r.music, r.ambient, r.low } do
				expectTrue(v > 0 and v <= 1, key .. " multiplier in (0, 1]")
			end
			expectTrue(r.fadeIn >= 0 and r.restore > 0 and r.hold > 0, key .. " timing")
		end
	end)

	t:test("duck envelope: fade in, hold, restore back to 1", function()
		local d = AudioMath.newDucker()
		AudioMath.addDuck(d, { Music = 0.25 }, 10, 2, 0.15, 0.8)
		expectTrue(near(AudioMath.duckMultiplier(d, "Music", 9.9), 1), "before start")
		expectTrue(near(AudioMath.duckMultiplier(d, "Music", 10), 1), "start of fade")
		local mid = AudioMath.duckMultiplier(d, "Music", 10.075)
		expectTrue(mid < 1 and mid > 0.25, "mid fade-in")
		expectTrue(near(AudioMath.duckMultiplier(d, "Music", 11), 0.25), "held")
		local restoring = AudioMath.duckMultiplier(d, "Music", 12.4)
		expectTrue(restoring > 0.25 and restoring < 1, "restoring")
		expectTrue(near(AudioMath.duckMultiplier(d, "Music", 12.8), 1), "restored")
		expectEqual(#d.requests, 0, "finished request pruned")
		expectTrue(near(AudioMath.duckMultiplier(d, "Ambient", 11), 1), "untargeted bus unaffected")
	end)

	t:test("overlapping ducks: lowest multiplier wins, never compounds, both restore", function()
		local d = AudioMath.newDucker()
		AudioMath.addDuck(d, { Music = 0.4 }, 0, 2.5, 0.15, 0.8) -- BossDeath
		AudioMath.addDuck(d, { Music = 0.25 }, 1.2, 5, 0.15, 0.8) -- Victory
		expectTrue(near(AudioMath.duckMultiplier(d, "Music", 1), 0.4), "first only")
		expectTrue(near(AudioMath.duckMultiplier(d, "Music", 2), 0.25), "min, not 0.1")
		expectTrue(near(AudioMath.duckMultiplier(d, "Music", 3.5), 0.25), "first finished, second held")
		expectEqual(#d.requests, 1, "first pruned after its restore")
		expectTrue(near(AudioMath.duckMultiplier(d, "Music", 7.0), 1), "all restored")
	end)

	t:test("clearDucking (encounter reset) restores immediately", function()
		local d = AudioMath.newDucker()
		AudioMath.addDuck(d, { Music = 0.25, Ambient = 0.4 }, 0, 5, 0.15, 0.8)
		expectTrue(AudioMath.duckMultiplier(d, "Music", 1) < 1)
		AudioMath.clearDucking(d)
		expectTrue(near(AudioMath.duckMultiplier(d, "Music", 1), 1))
		expectTrue(near(AudioMath.duckMultiplier(d, "Ambient", 1), 1))
	end)

	t:test("ducking never touches the player's settings (pure multiplier)", function()
		local settings = { Master = 80, Music = 40 }
		local d = AudioMath.newDucker()
		AudioMath.addDuck(d, { Music = 0.25 }, 0, 1, 0, 0.5)
		local duck = AudioMath.duckMultiplier(d, "Music", 0.5)
		local v = AudioMath.effectiveVolume(settings.Master, settings.Music, 0.25, duck)
		expectTrue(near(v, 0.8 * 0.4 * 0.25 * 0.25))
		expectEqual(settings.Music, 40)
		expectEqual(AudioMath.effectiveVolume(0, settings.Music, 0.25, duck), 0, "mute still wins")
	end)

	t:test("separation delay: Victory waits for BossDeath without blocking", function()
		expectEqual(AudioMath.separationDelay(nil, 5, 1.2), 0)
		expectTrue(near(AudioMath.separationDelay(5, 5, 1.2), 1.2))
		expectTrue(near(AudioMath.separationDelay(5, 5.5, 1.2), 0.7))
		expectEqual(AudioMath.separationDelay(5, 10, 1.2), 0)
		expectTrue(Audio.VictoryAfterBossDeath > 0 and Audio.VictoryAfterBossDeath <= 2)
	end)

	-- Diagnostics --------------------------------------------------------------------------

	t:test("tryPlay rejection reasons: RateLimited then ConcurrencyLimited", function()
		local limiter = AudioMath.newLimiter()
		local ok, reason = AudioMath.tryPlay(limiter, "X", 0, 1, 2, 0.1)
		expectTrue(ok and reason == nil)
		ok, reason = AudioMath.tryPlay(limiter, "X", 0.05, 1, 2, 0.1)
		expectEqual(ok, false)
		expectEqual(reason, AudioMath.Reasons.RateLimited)
		AudioMath.tryPlay(limiter, "X", 0.2, 1, 2, 0.1)
		ok, reason = AudioMath.tryPlay(limiter, "X", 0.4, 1, 2, 0.1)
		expectEqual(ok, false)
		expectEqual(reason, AudioMath.Reasons.ConcurrencyLimited)
	end)

	t:test("all rejection reasons are defined", function()
		for _, name in
			{
				"MissingAsset",
				"NotLoaded",
				"Muted",
				"RateLimited",
				"ConcurrencyLimited",
				"InvalidPosition",
				"PoolUnavailable",
				"EncounterCleanup",
			}
		do
			expectEqual(AudioMath.Reasons[name], name)
		end
	end)

	t:test("log: counts per outcome, bounded buffer, finish counted once", function()
		local log = AudioMath.newLog(3)
		local a = AudioMath.logRequest(log, 0, "Victory", "test", true, nil, 0.3)
		AudioMath.logRequest(log, 1, "FoJImpact", "test", false, AudioMath.Reasons.Muted, 0)
		AudioMath.logRequest(log, 2, "BossDeath", "test", false, AudioMath.Reasons.EncounterCleanup, 0)
		local d = AudioMath.logRequest(log, 3, "DemonDeath", "test", true, nil, 0.1)
		expectEqual(#log.entries, 3, "capacity")
		expectEqual(log.entries[1].key, "FoJImpact", "oldest dropped")
		expectEqual(log.counts.Started, 2)
		expectEqual(log.counts.Muted, 1)
		expectEqual(log.counts.EncounterCleanup, 1)
		AudioMath.finishEntry(log, a, false)
		AudioMath.finishEntry(log, a, true)
		AudioMath.finishEntry(log, d, true)
		expectEqual(log.counts.Completed, 1)
		expectEqual(log.counts.Interrupted, 1)
		expectTrue(a.completed and not a.interrupted)
		expectTrue(d.interrupted)
	end)

	t:test("pool capacity and diagnostics capacity are bounded", function()
		expectTrue(Audio.PoolSize >= 8 and Audio.PoolSize <= 64)
		expectTrue(Audio.DiagnosticsCapacity >= 20 and Audio.DiagnosticsCapacity <= 1000)
		expectTrue(Audio.MixerStep > 0 and Audio.MixerStep <= 0.1)
		expectTrue(Audio.PriorityMaxSlots.Low < Audio.PoolSize, "Low cannot fill the pool")
	end)
end
