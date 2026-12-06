--!strict
-- P2.1: developer dashboard command definitions and request validation.
local DevCommands = require("../src/shared/DevCommands")

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue

	t:test("eight dashboard tabs; every command has a tab, section and description", function()
		expectEqual(#DevCommands.Tabs, 8)
		for _, command in DevCommands.List do
			expectTrue(table.find(DevCommands.Tabs, command.tab) ~= nil, command.id)
			expectTrue(#command.section > 0 and #command.description > 0, command.id)
			expectTrue(#command.id <= DevCommands.MaxIdLength, command.id)
		end
	end)

	t:test("valid server requests accepted with normalised arguments", function()
		local command, value = DevCommands.check("Damage10", nil)
		expectEqual(command and command.id, "Damage10")
		expectEqual(value, nil)
		local level, n = DevCommands.check("SetLevel", 60)
		expectTrue(level ~= nil)
		expectEqual(n, 60)
		local bench, count = DevCommands.check("BenchCount", 200)
		expectTrue(bench ~= nil)
		expectEqual(count, 200)
		local foj, preset = DevCommands.check("FoJPreset", "FoJTargets5")
		expectTrue(foj ~= nil)
		expectEqual(preset, "FoJTargets5")
	end)

	t:test("invalid developer requests rejected", function()
		local bad: { any } = {
			{ nil, nil },
			{ 42, nil },
			{ "", nil },
			{ string.rep("x", 100), nil },
			{ "NotACommand", nil },
			{ "Damage10", 5 }, -- no argument allowed
			{ "SetLevel", nil },
			{ "SetLevel", 0 },
			{ "SetLevel", 256 },
			{ "SetLevel", 10.5 },
			{ "SetLevel", 0 / 0 },
			{ "SetLevel", "60" },
			{ "BenchCount", 300 },
			{ "BenchCount", "200" }, -- type must match the option
			{ "FoJPreset", "GodMode" },
			{ "Quality", "Low" }, -- client-only commands are never run by the server
			{ "AudioMixer", nil },
		}
		for index, case in bad do
			local command = DevCommands.check(case[1], case[2])
			expectEqual(command, nil, "bad request " .. index)
		end
	end)

	t:test("search matches label, description, section and tab (case-insensitive)", function()
		local byId = DevCommands.ById
		expectTrue(DevCommands.matches(byId.ForceNova, "nova"))
		expectTrue(DevCommands.matches(byId.ForceNova, "ATTACKS"))
		expectTrue(DevCommands.matches(byId.ForceNova, "boss testing"))
		expectTrue(DevCommands.matches(byId.ForceNova, ""))
		expectEqual(DevCommands.matches(byId.ForceNova, "xyz123"), false)
	end)
end
