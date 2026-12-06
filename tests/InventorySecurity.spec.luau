--!strict
-- P2.2: production restrictions (source checks) and stat-status consistency.
local fs = require("@lune/fs")
local EquipmentStats = require("../src/shared/Inventory/EquipmentStats")
local StatsConfig = require("../src/shared/Config/Items/Stats")
local InventoryRequest = require("../src/shared/Inventory/InventoryRequest")
local InventoryConfig = require("../src/shared/Config/Inventory")

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue

	t:test("no production item-generation remote: dev tools are Studio-only DevService functions", function()
		local net = fs.readFile("src/shared/Net.luau")
		expectTrue(string.find(net, "InventoryDev", 1, true) == nil, "Net never declares InventoryDev")
		expectTrue(string.find(net, "ItemInspect", 1, true) == nil, "Net never declares ItemInspect")
		local dev = fs.readFile("src/server/Services/InventoryDevService.luau")
		expectTrue(
			string.find(dev, 'DevService.RegisterFunction("InventoryDev"', 1, true) ~= nil,
			"registered via DevService"
		)
		local devService = fs.readFile("src/server/Services/DevService.luau")
		expectTrue(string.find(devService, "if not RunService:IsStudio() then", 1, true) ~= nil, "DevService gated")
		local inventory = fs.readFile("src/server/Services/InventoryService.luau")
		expectTrue(string.find(inventory, 'Instance.new("RemoteFunction")', 1, true) == nil, "no remote function")
	end)

	t:test("the inventory request protocol has no action that creates items", function()
		for action in InventoryRequest.Actions do
			expectTrue(
				not string.find(string.lower(action), "grant") and not string.find(string.lower(action), "generate"),
				"action " .. action
			)
		end
		local request, reason = InventoryRequest.validate(InventoryConfig, 60, { action = "Grant", seq = 1, rev = 0 })
		expectEqual(request, nil)
		expectTrue(reason ~= nil, "rejected")
	end)

	t:test("Config/Items/Stats status matches EquipmentStats Functional / DisplayOnly", function()
		for stat, def in StatsConfig.Defs do
			local expected = EquipmentStats.status(stat, "Global")
			expectEqual(def.status, expected)
		end
	end)
end
