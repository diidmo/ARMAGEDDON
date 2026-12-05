--!strict
local Experience = require("../src/shared/Config/Experience")
local Progression = require("../src/shared/Util/Progression")
local SaveSchema = require("../src/shared/Data/SaveSchema")

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue

	local function newCharacter(): any
		return SaveSchema.createCharacter("c", "Archangel", "Trade")
	end

	t:test("XP to next level = floor(100 × level^1.65), 0 at max level", function()
		expectEqual(Progression.experienceToNext(Experience, 1), 100)
		expectEqual(Progression.experienceToNext(Experience, 2), 313)
		expectEqual(Progression.experienceToNext(Experience, 3), 612)
		expectEqual(Progression.experienceToNext(Experience, 10), 4466)
		expectEqual(Progression.experienceToNext(Experience, 60), 85891)
		expectEqual(Progression.experienceToNext(Experience, 254), 928914)
		expectEqual(Progression.experienceToNext(Experience, 255), 0)
	end)

	t:test("normal monster XP = floor(25 × monsterLevel^1.3)", function()
		expectEqual(Progression.monsterExperience(Experience, 1), 25)
		expectEqual(Progression.monsterExperience(Experience, 2), 61)
		expectEqual(Progression.monsterExperience(Experience, 10), 498)
		expectEqual(Progression.monsterExperience(Experience, 50), 4042)
		expectEqual(Progression.monsterExperience(Experience, 150), 16860)
	end)

	t:test("low-level penalty: free up to 10 below, then -5 points per level, min 1%", function()
		local function near(a: number, b: number): boolean
			return math.abs(a - b) < 1e-9
		end
		expectEqual(Progression.levelPenaltyMultiplier(Experience, 20, 20), 1)
		expectEqual(Progression.levelPenaltyMultiplier(Experience, 20, 10), 1, "exactly 10 below")
		expectTrue(near(Progression.levelPenaltyMultiplier(Experience, 21, 10), 0.95), "11 below")
		expectTrue(near(Progression.levelPenaltyMultiplier(Experience, 30, 10), 0.5), "20 below")
		expectTrue(near(Progression.levelPenaltyMultiplier(Experience, 40, 10), 0.01), "30 below hits 1%")
		expectTrue(near(Progression.levelPenaltyMultiplier(Experience, 200, 1), 0.01), "floor stays 1%")
		expectEqual(Progression.levelPenaltyMultiplier(Experience, 5, 50), 1, "no bonus above the player")
	end)

	t:test("kill XP applies the penalty, minimum 1 XP, 0 at max level", function()
		expectEqual(Progression.killExperience(Experience, 1, 1), 25)
		expectEqual(Progression.killExperience(Experience, 5, 50), 4042, "higher monster: base XP only")
		expectEqual(Progression.killExperience(Experience, 30, 10), math.floor(498 * 0.5))
		expectEqual(Progression.killExperience(Experience, 254, 1), 1, "1% of 25 floors to 0 -> minimum 1")
		expectEqual(Progression.killExperience(Experience, 255, 255), 0)
		expectEqual(Progression.killExperience(Experience, 1, 1, "Boss"), 25, "rarity multipliers are 1 for now")
		expectEqual(Progression.killExperience(Experience, 1, 1, nil, 1), 50, "increased XP hook")
	end)

	t:test("XP carries over and one reward can grant several levels", function()
		local c = newCharacter()
		expectEqual(Progression.addExperience(Experience, c, 99), 0)
		expectEqual(c.level, 1)
		expectEqual(c.experience, 99)
		expectEqual(Progression.addExperience(Experience, c, 1), 1)
		expectEqual(c.level, 2)
		expectEqual(c.experience, 0)

		local d = newCharacter()
		expectEqual(Progression.addExperience(Experience, d, 100 + 313 + 50), 2, "1 -> 3 at once")
		expectEqual(d.level, 3)
		expectEqual(d.experience, 50, "overflow carried")
		expectEqual(d.unspentAttributePoints, 6)
		expectEqual(d.unspentSkillPoints, 2)
	end)

	t:test("level cap 255: never exceeded, XP 0, exact point totals", function()
		local c = newCharacter()
		expectEqual(Progression.addExperience(Experience, c, 1e12), 254)
		expectEqual(c.level, 255)
		expectEqual(c.experience, 0)
		expectEqual(c.unspentAttributePoints, 762)
		expectEqual(c.unspentSkillPoints, 254)
		expectEqual(Progression.addExperience(Experience, c, 1000), 0, "no XP past the cap")
		expectEqual(c.experience, 0)
		expectTrue(Progression.isConsistent(Experience, c))
	end)

	t:test("invalid XP amounts are ignored and levels are never lost", function()
		local c = newCharacter()
		Progression.addExperience(Experience, c, 150)
		for _, bad in { 0, -50, 0 / 0, math.huge, -math.huge } do
			expectEqual(Progression.addExperience(Experience, c, bad), 0)
		end
		expectEqual(c.level, 2)
		expectEqual(c.experience, 50)
	end)

	t:test("valid allocation is atomic and keeps earned = allocated + unspent", function()
		local c = newCharacter()
		Progression.setLevel(Experience, c, 11) -- 30 points
		expectEqual(c.unspentAttributePoints, 30)
		local ok = Progression.allocate(c, "intelligence", 10, 1000)
		expectTrue(ok)
		expectEqual(c.attributes.intelligence, 10)
		expectEqual(c.unspentAttributePoints, 20)
		expectTrue(Progression.allocate(c, "vitality", 20, 1000))
		expectEqual(c.unspentAttributePoints, 0)
		expectTrue(Progression.isConsistent(Experience, c))
	end)

	t:test("insufficient and invalid allocations change nothing", function()
		local c = newCharacter()
		Progression.setLevel(Experience, c, 2) -- 3 points
		local cases: { { any } } = {
			{ "strength", 4, "NotEnoughPoints" },
			{ "luck", 1, "InvalidAttribute" },
			{ 5, 1, "InvalidAttribute" },
			{ "strength", 0, "InvalidAmount" },
			{ "strength", -1, "InvalidAmount" },
			{ "strength", 1.5, "InvalidAmount" },
			{ "strength", 0 / 0, "InvalidAmount" },
			{ "strength", math.huge, "InvalidAmount" },
			{ "strength", -math.huge, "InvalidAmount" },
			{ "strength", "1", "InvalidAmount" },
			{ "strength", nil, "InvalidAmount" },
			{ "strength", 1001, "InvalidAmount" },
		}
		for _, case in cases do
			local ok, reason = Progression.allocate(c, case[1], case[2], 1000)
			expectEqual(ok, false, tostring(case[2]))
			expectEqual(reason, case[3], tostring(case[2]))
		end
		expectEqual(c.unspentAttributePoints, 3)
		expectEqual(c.attributes.strength, 0)
		expectTrue(Progression.isConsistent(Experience, c))
	end)

	t:test("reset attributes refunds every point", function()
		local c = newCharacter()
		Progression.setLevel(Experience, c, 5)
		Progression.allocate(c, "strength", 7, 1000)
		Progression.allocate(c, "dexterity", 5, 1000)
		Progression.resetAttributes(Experience, c)
		expectEqual(c.attributes.strength, 0)
		expectEqual(c.attributes.dexterity, 0)
		expectEqual(c.unspentAttributePoints, 12)
		expectTrue(Progression.isConsistent(Experience, c))
	end)

	t:test("setLevel clamps and keeps point totals consistent", function()
		local c = newCharacter()
		for _, level in { 60, 150, 254, 255, 999, -5, 1 } do
			Progression.setLevel(Experience, c, level)
			expectTrue(c.level >= 1 and c.level <= 255)
			expectEqual(c.unspentAttributePoints, (c.level - 1) * 3)
			expectEqual(c.unspentSkillPoints, c.level - 1)
			expectTrue(Progression.isConsistent(Experience, c), "level " .. level)
		end
		Progression.setLevel(Experience, c, 60)
		Progression.allocate(c, "vitality", 100, 1000)
		Progression.resetProgression(Experience, c)
		expectEqual(c.level, 1)
		expectEqual(c.attributes.vitality, 0)
		expectEqual(c.unspentAttributePoints, 0)
		expectEqual(c.unspentSkillPoints, 0)
	end)

	t:test("bonus points (future quest rewards) count as earned", function()
		local c = newCharacter()
		c.bonusAttributePoints = 5
		Progression.resetAttributes(Experience, c)
		expectEqual(c.unspentAttributePoints, 5)
		c.bonusSkillPoints = 2
		c.unspentSkillPoints = 2
		expectTrue(Progression.isConsistent(Experience, c))
	end)

	t:test("only XP-eligible kills with a credited player pay", function()
		expectTrue(Progression.isRewardableRemoval("Killed", true, true))
		expectEqual(Progression.isRewardableRemoval("Killed", false, true), false, "dev spawn / not eligible")
		expectEqual(Progression.isRewardableRemoval("Killed", true, false), false, "no killer")
		expectEqual(Progression.isRewardableRemoval("Reset", true, true), false)
		expectEqual(Progression.isRewardableRemoval("Cleared", true, true), false)
	end)
end
