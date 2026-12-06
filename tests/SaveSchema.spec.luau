--!strict
local SaveSchema = require("../src/shared/Data/SaveSchema")

return function(t)
	local expectEqual, expectTrue, expectError = t.expectEqual, t.expectTrue, t.expectError

	t:test("migrate(nil) returns a fresh profile at the current version", function()
		local profile = SaveSchema.migrate(nil)
		expectEqual(profile.schemaVersion, SaveSchema.CURRENT_VERSION)
		expectEqual(next(profile.characters), nil, "no characters")
		expectEqual(profile.activeCharacterId, nil)
		expectTrue(profile.stash.Trade ~= nil and profile.stash.SSF ~= nil, "stash separated per game mode")
	end)

	t:test("default profiles do not share tables", function()
		local a = SaveSchema.createDefaultProfile()
		local b = SaveSchema.createDefaultProfile()
		expectTrue(a.characters ~= b.characters)
		expectTrue(a.stash.Trade ~= b.stash.Trade)
	end)

	t:test("createCharacter starts at level 1 with no points", function()
		local c = SaveSchema.createCharacter("id-1", "Archangel", "Trade")
		expectEqual(c.level, 1)
		expectEqual(c.experience, 0)
		expectEqual(c.unspentAttributePoints, 0)
		expectEqual(c.unspentSkillPoints, 0)
		expectEqual(c.attributes.intelligence, 0)
		expectEqual(c.gameMode, "Trade")
	end)

	t:test("createCharacter rejects invalid input", function()
		expectError(function()
			SaveSchema.createCharacter("", "Archangel", "Trade")
		end, "character id")
		expectError(function()
			SaveSchema.createCharacter("id", "Archangel", "Hardcore" :: any)
		end, "game mode")
	end)

	t:test("migrate keeps current-version data intact", function()
		local profile = SaveSchema.createDefaultProfile()
		profile.characters.abc = SaveSchema.createCharacter("abc", "Archangel", "SSF")
		profile.activeCharacterId = "abc"
		local migrated = SaveSchema.migrate(profile)
		expectEqual(migrated.activeCharacterId, "abc")
		expectEqual(migrated.characters.abc.gameMode, "SSF")
	end)

	t:test("v1 -> v2 migration adds bonus point counters and skills", function()
		local migrated: any = SaveSchema.migrate({
			schemaVersion = 1,
			activeCharacterId = "a",
			characters = {
				a = { id = "a", classId = "Archangel", gameMode = "Trade", level = 7, experience = 12 },
			},
			stash = { Trade = {}, SSF = {} },
		})
		-- P2.2: migration continues to the current version (v3); the v1 -> v2 step still runs.
		expectEqual(migrated.schemaVersion, SaveSchema.CURRENT_VERSION)
		expectEqual(migrated.characters.a.bonusAttributePoints, 0)
		expectEqual(migrated.characters.a.bonusSkillPoints, 0)
		expectEqual(type(migrated.characters.a.skills), "table")
		expectEqual(migrated.characters.a.level, 7, "existing data kept")
	end)

	t:test("createCharacter includes v2 fields", function()
		local c = SaveSchema.createCharacter("x", "Archangel", "SSF")
		expectEqual(c.bonusAttributePoints, 0)
		expectEqual(c.bonusSkillPoints, 0)
		expectEqual(type(c.skills), "table")
	end)

	t:test("migrate refuses data from a newer schema version", function()
		expectError(function()
			SaveSchema.migrate({ schemaVersion = SaveSchema.CURRENT_VERSION + 1 })
		end, "newer than supported")
	end)

	t:test("migrate rejects malformed data", function()
		expectError(function()
			SaveSchema.migrate("not a table")
		end)
		expectError(function()
			SaveSchema.migrate({ schemaVersion = 0 })
		end)
		expectError(function()
			SaveSchema.migrate({})
		end)
	end)

	t:test("migrate runs registered migration steps in order", function()
		-- Simulate a future v2 by temporarily registering a step and bumping the version.
		local originalVersion = SaveSchema.CURRENT_VERSION
		SaveSchema.CURRENT_VERSION = originalVersion + 1
		SaveSchema._migrations[originalVersion] = function(data)
			data.migratedMarker = true
			data.schemaVersion += 1
			return data
		end

		local ok, err = pcall(function()
			local migrated: any = SaveSchema.migrate({
				schemaVersion = originalVersion,
				characters = {},
				stash = { Trade = {}, SSF = {} },
			})
			expectEqual(migrated.schemaVersion, originalVersion + 1)
			expectEqual(migrated.migratedMarker, true)
		end)

		SaveSchema.CURRENT_VERSION = originalVersion
		SaveSchema._migrations[originalVersion] = nil
		if not ok then
			error(err, 0)
		end
	end)
end
