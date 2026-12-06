--!strict
-- P2.2 input fix: UI hotkeys (I, O, C, F4) – decisions and regression guards.
local fs = require("@lune/fs")
local HotkeysConfig = require("../src/shared/Config/Hotkeys")
local HotkeyRules = require("../src/shared/Util/HotkeyRules")
local SettingsConfig = require("../src/shared/Config/Settings")

local CONTROLLERS = "src/client/Controllers/"

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue

	local function binding(id: string): any
		for _, entry in HotkeysConfig.Bindings do
			if entry.id == id then
				return entry
			end
		end
		return nil
	end

	t:test("the four UI shortcuts are configured with unique keys", function()
		expectEqual(binding("Inventory").key, "I")
		expectEqual(binding("Settings").key, "O")
		expectEqual(binding("CharacterPanel").key, "C")
		expectEqual(binding("DevDashboard").key, "F4")
		local seen = {}
		for _, entry in HotkeysConfig.Bindings do
			expectTrue(seen[entry.key] == nil, "duplicate key " .. entry.key)
			seen[entry.key] = true
		end
		expectTrue(HotkeysConfig.Priority > 2000, "above Roblox's default camera bindings (2000)")
	end)

	t:test("decide: press handled, typing and releases ignored", function()
		expectEqual(HotkeyRules.decide("Begin", false), "Handled")
		expectEqual(HotkeyRules.decide("Begin", true), "IgnoredTyping")
		expectEqual(HotkeyRules.decide("End", false), "IgnoredState")
		expectEqual(HotkeyRules.decide("Cancel", false), "IgnoredState")
		for _, decision in { "Handled", "IgnoredTyping", "IgnoredState" } do
			expectTrue(HotkeyRules.Reasons[decision] ~= nil, "reason text " .. decision)
		end
	end)

	t:test("conflicts: reports the default camera on I and O, never our own actions", function()
		local bound = {
			RbxCameraKeypress = { keys = { "Left", "Right", "I", "O" }, priority = 2000 },
			ArmageddonHotkey_Inventory = { keys = { "I" }, priority = 3000 },
			SomethingElse = { keys = { "Q" }, priority = 2000 },
		}
		local conflicts = HotkeyRules.conflicts(bound, HotkeysConfig.Bindings, "ArmageddonHotkey_")
		expectEqual(#conflicts, 2)
		expectEqual(conflicts[1].key, "I")
		expectEqual(conflicts[1].action, "RbxCameraKeypress")
		expectEqual(conflicts[2].key, "O")
		expectTrue(HotkeysConfig.EngineBoundKeys.I ~= nil and HotkeysConfig.EngineBoundKeys.O ~= nil, "documented")
	end)

	t:test("every hotkey is bound through InputController.BindHotkey by a controller", function()
		local all = ""
		for _, name in fs.readDir(CONTROLLERS) do
			all ..= fs.readFile(CONTROLLERS .. name)
		end
		for _, entry in HotkeysConfig.Bindings do
			expectTrue(
				string.find(all, 'InputController.BindHotkey("' .. entry.id .. '"', 1, true) ~= nil,
				"BindHotkey for " .. entry.id
			)
		end
	end)

	t:test("regression: no controller reads a UI toggle key from InputBegan behind gameProcessed", function()
		for _, name in fs.readDir(CONTROLLERS) do
			local source = fs.readFile(CONTROLLERS .. name)
			for _, entry in HotkeysConfig.Bindings do
				expectTrue(
					string.find(source, "Enum.KeyCode." .. entry.key .. "%f[%W]") == nil,
					name .. " references Enum.KeyCode." .. entry.key .. " directly (use BindHotkey)"
				)
			end
		end
	end)

	t:test("the client bootstrap isolates controller failures", function()
		local bootstrap = fs.readFile("src/client/init.client.luau")
		expectTrue(string.find(bootstrap, "xpcall", 1, true) ~= nil, "xpcall per phase")
		expectTrue(string.find(bootstrap, "ClientDiagnostics.fail", 1, true) ~= nil, "failures recorded")
	end)

	t:test("settings controls list shows every hotkey", function()
		for _, entry in HotkeysConfig.Bindings do
			local found = false
			for _, row in SettingsConfig.Controls do
				found = found or row[2] == entry.key
			end
			expectTrue(found, "Controls list has " .. entry.key)
		end
	end)
end
