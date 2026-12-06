--!strict
-- M9 audio: config validity, volume math, concurrency limits, crossfade.
local Audio = require("../src/shared/Config/Audio")
local AudioMath = require("../src/shared/Util/AudioMath")

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue

	t:test("default volumes: Master 80, Music 40, Combat 80, Environment 40, UI 60", function()
		local v = Audio.DefaultVolumes
		expectEqual(v.Master, 80)
		expectEqual(v.Music, 40)
		expectEqual(v.Combat, 80)
		expectEqual(v.Environment, 40)
		expectEqual(v.UI, 60)
	end)

	t:test("every sound entry is valid; ids are empty or rbxassetid://<number>", function()
		local categories = {}
		for _, c in Audio.Categories do
			categories[c] = true
			expectTrue(Audio.DefaultVolumes[c] ~= nil, "category has a default volume")
		end
		local function validId(id: string): boolean
			return id == "" or string.match(id, "^rbxassetid://%d+$") ~= nil
		end
		for key, e in Audio.Sounds do
			expectTrue(categories[e.category] == true, key .. " category")
			expectTrue(e.volume >= 0 and e.volume <= 1, key .. " volume")
			expectTrue(e.maxConcurrent >= 1, key .. " maxConcurrent")
			expectTrue(e.minInterval >= 0 and e.duration > 0, key .. " timing")
			expectTrue(e.pitchVariance >= 0 and e.pitchVariance < 0.5, key .. " pitch")
			expectTrue(validId(e.id), key .. " id")
		end
		for _, group in { Audio.Ambient, Audio.Music } do
			for key, e in group do
				expectTrue(categories[e.category] == true and validId(e.id), key)
			end
		end
	end)

	t:test("owner-supplied asset ids: every hook and loop has a numeric rbxassetid", function()
		local count = 0
		for key, e in Audio.Sounds do
			expectTrue(string.match(e.id, "^rbxassetid://%d+$") ~= nil, key .. " has an id")
			count += 1
		end
		for _, group in { Audio.Ambient, Audio.Music } do
			for key, e in group do
				expectTrue(string.match(e.id, "^rbxassetid://%d+$") ~= nil, key .. " has an id")
				count += 1
			end
		end
		expectEqual(count, 28)
		expectEqual(Audio.Sounds.UIOpen.id, "rbxassetid://81126629557415")
		expectEqual(Audio.Music.Boss.id, "rbxassetid://77625915647408")
		expectEqual(Audio.Ambient.Lava.id, "rbxassetid://103793752662230")
	end)

	t:test("loops vs one-shots: music and ambience are loop entries; Victory is a one-shot", function()
		expectEqual(Audio.Sounds.Victory.category, "Music")
		expectEqual(Audio.Music.Normal.category, "Music")
		expectEqual(Audio.Ambient.Portals.category, "Environment")
		expectTrue(Audio.MaxOneShotSeconds > 0 and Audio.PoolSize >= 8)
	end)

	t:test("all required hooks exist", function()
		for _, key in
			{
				"HolyBoltCast",
				"HolyBoltImpact",
				"FoJBuildup",
				"FoJImpact",
				"CriticalHit",
				"PlayerDamaged",
				"PlayerDeath",
				"Dodge",
				"LevelUp",
				"DemonAttack",
				"DemonDeath",
				"ImpFireballCast",
				"EnemyProjectileImpact",
				"BossIntro",
				"BossSlam",
				"BossCleave",
				"BossNova",
				"SummonVortex",
				"SummonEruption",
				"PhaseTransition",
				"BossDeath",
				"Victory",
				"UIClick",
			}
		do
			expectTrue(Audio.Sounds[key] ~= nil, key)
		end
		expectTrue(Audio.Ambient.Lava ~= nil and Audio.Ambient.Portals ~= nil)
		expectTrue(Audio.Music.Normal ~= nil and Audio.Music.Boss ~= nil)
	end)

	t:test("volume math: master x category x base, clamped", function()
		expectTrue(math.abs(AudioMath.effectiveVolume(80, 80, 0.5) - 0.32) < 1e-9)
		expectEqual(AudioMath.effectiveVolume(0, 100, 1), 0)
		expectEqual(AudioMath.effectiveVolume(100, 100, 1), 1)
		expectEqual(AudioMath.effectiveVolume(150, 120, 2), 1, "clamped to 1")
		expectEqual(AudioMath.effectiveVolume(-20, 50, 1), 0)
		expectEqual(AudioMath.effectiveVolume(0 / 0, 50, 1), 0, "NaN safe")
		expectEqual(AudioMath.clampPercent(42.6), 43)
		expectEqual(AudioMath.step(95, 10), 100)
		expectEqual(AudioMath.step(5, -10), 0)
	end)

	t:test("concurrency: at most maxConcurrent at once, freed when finished", function()
		local limiter = AudioMath.newLimiter()
		expectTrue(AudioMath.tryPlay(limiter, "Hit", 0, 1, 2, 0))
		expectTrue(AudioMath.tryPlay(limiter, "Hit", 0, 1, 2, 0))
		expectEqual(AudioMath.tryPlay(limiter, "Hit", 0, 1, 2, 0), false, "third is throttled")
		expectEqual(AudioMath.tryPlay(limiter, "Hit", 0.5, 1, 2, 0), false)
		expectTrue(AudioMath.tryPlay(limiter, "Hit", 1, 1, 2, 0), "slot freed after duration")
		expectTrue(AudioMath.tryPlay(limiter, "Other", 0, 1, 2, 0), "keys are independent")
	end)

	t:test("AoE throttling: 30 impacts in one frame play at most maxConcurrent", function()
		local limiter = AudioMath.newLimiter()
		local e = Audio.Sounds.FoJImpact
		local played = 0
		for _ = 1, 30 do
			if AudioMath.tryPlay(limiter, "FoJImpact", 10, e.duration, e.maxConcurrent, e.minInterval) then
				played += 1
			end
		end
		expectEqual(played, 1, "minInterval allows one per frame")
		expectTrue(played <= e.maxConcurrent)
	end)

	t:test("minimum interval between starts", function()
		local limiter = AudioMath.newLimiter()
		expectTrue(AudioMath.tryPlay(limiter, "K", 0, 0.1, 10, 0.25))
		expectEqual(AudioMath.tryPlay(limiter, "K", 0.2, 0.1, 10, 0.25), false)
		expectTrue(AudioMath.tryPlay(limiter, "K", 0.25, 0.1, 10, 0.25))
	end)

	t:test("crossfade weights", function()
		local a, b = AudioMath.crossfade(0, 2)
		expectEqual(a, 1)
		expectEqual(b, 0)
		a, b = AudioMath.crossfade(1, 2)
		expectEqual(a, 0.5)
		expectEqual(b, 0.5)
		a, b = AudioMath.crossfade(5, 2)
		expectEqual(a, 0)
		expectEqual(b, 1)
		a, b = AudioMath.crossfade(1, 0)
		expectEqual(b, 1)
	end)

	-- Fix after P2.1: Roblox default character sounds (footsteps etc.) are disabled.
	t:test("default character sounds: footsteps and all other default sounds are listed", function()
		local spec = Audio.DefaultCharacterSounds
		for _, name in
			{ "Running", "Jumping", "Landing", "FreeFalling", "Climbing", "Swimming", "Splash", "GettingUp", "Died" }
		do
			expectTrue(table.find(spec.Names, name) ~= nil, name .. " listed")
		end
		expectTrue(table.find(spec.Parents, "HumanoidRootPart") ~= nil, "root part covered")
		expectTrue(table.find(spec.Parents, "Head") ~= nil, "legacy head sounds covered")
	end)

	t:test("isDefaultCharacterSound matches only default names under character parts", function()
		local spec = Audio.DefaultCharacterSounds
		expectTrue(AudioMath.isDefaultCharacterSound("Running", "HumanoidRootPart", spec), "footsteps")
		expectTrue(AudioMath.isDefaultCharacterSound("Died", "Head", spec), "legacy death sound")
		expectTrue(not AudioMath.isDefaultCharacterSound("Running", "SoundService", spec), "other parent")
		expectTrue(not AudioMath.isDefaultCharacterSound("Dodge", "HumanoidRootPart", spec), "custom name")
		for key in Audio.Sounds do
			expectTrue(table.find(spec.Names, key) == nil, key .. " is not a default character sound name")
		end
	end)

	t:test("RbxCharacterSounds override is mapped into StarterPlayerScripts and is empty", function()
		local fs = require("@lune/fs")
		local serde = require("@lune/serde")
		local project = serde.decode("json", fs.readFile("default.project.json"))
		local scripts = project.tree.StarterPlayer.StarterPlayerScripts
		local entry = scripts.RbxCharacterSounds
		expectTrue(entry ~= nil, "RbxCharacterSounds entry exists")
		expectEqual(entry["$path"], "src/player/RbxCharacterSounds.client.luau")
		local source = fs.readFile(entry["$path"])
		for line in string.gmatch(source, "[^\n]+") do
			expectTrue(string.match(line, "^%s*%-%-") ~= nil or string.match(line, "^%s*$") ~= nil, "comment only")
		end
	end)
end
