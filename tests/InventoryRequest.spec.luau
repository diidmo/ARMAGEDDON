--!strict
-- P2.2: client request validation, stale / repeated requests, rate limiting, messages.
local Fixtures = require("./InventoryFixtures")
local InventoryRequest = require("../src/shared/Inventory/InventoryRequest")
local InventoryMessages = require("../src/shared/Inventory/InventoryMessages")
local Loadout = require("../src/shared/Inventory/Loadout")
local RateLimiter = require("../src/shared/Util/RateLimiter")

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue
	local config = Fixtures.config

	local function validate(raw: any)
		return InventoryRequest.validate(config, 60, raw)
	end

	t:test("malformed requests are rejected without errors", function()
		local cases: { any } = {
			nil,
			"Move",
			42,
			{},
			{ action = "Move" },
			{ action = 5, seq = 1, rev = 0 },
			{ action = "Explode", seq = 1, rev = 0 },
			{ action = "Sort", seq = 0, rev = 0 },
			{ action = "Sort", seq = 1.5, rev = 0 },
			{ action = "Sort", seq = 0 / 0, rev = 0 },
			{ action = "Sort", seq = math.huge, rev = 0 },
			{ action = "Sort", seq = 1, rev = -1 },
			{ action = "Sort", seq = 1, rev = 0, extra = true },
			{ action = "Move", seq = 1, rev = 0, from = 1, to = 2 }, -- itemId missing
			{ action = "Move", seq = 1, rev = 0, from = 1, to = 61, itemId = "a-1" },
			{ action = "Move", seq = 1, rev = 0, from = "1", to = 2, itemId = "a-1" },
			{ action = "Equip", seq = 1, rev = 0, index = 1, slot = string.rep("x", 100), itemId = "a-1" },
			{ action = "Equip", seq = 1, rev = 0, index = 1, itemId = string.rep("x", 100) },
			{ action = string.rep("A", 1000), seq = 1, rev = 0 },
		}
		for index = 1, #cases + 1 do
			local ok, request, reason = pcall(validate, cases[index])
			expectTrue(ok, "never errors")
			expectEqual(request, nil, "case " .. index .. " rejected")
			expectTrue(type(reason) == "string", "reason given")
		end
	end)

	t:test("valid requests produce clean copies", function()
		local request = validate({ action = "Equip", seq = 3, rev = 2, index = 7, itemId = "abc-1" })
		expectTrue(request ~= nil, "valid")
		expectEqual(request.index, 7)
		expectEqual(request.slot, nil)
		expectTrue(validate({ action = "Sort", seq = 1, rev = 0 }) ~= nil, "sort")
		expectTrue(
			validate({ action = "Unequip", seq = 1, rev = 0, slot = "Helmet", itemId = "a-1" }) ~= nil,
			"unequip"
		)
	end)

	t:test("repeated (replayed) requests are rejected by sequence number", function()
		local state = Fixtures.state()
		local request = validate({ action = "Sort", seq = 5, rev = 0 })
		expectTrue((InventoryRequest.checkState(request, state, 4)), "fresh")
		local ok, reason = InventoryRequest.checkState(request, state, 5)
		expectTrue(not ok, "same seq rejected")
		expectEqual(reason, "Duplicate")
		expectTrue(not InventoryRequest.checkState(request, state, 9), "older seq rejected")
	end)

	t:test("stale revisions and wrong item ids are rejected", function()
		local state, ctx = Fixtures.state(), Fixtures.context()
		local ring = Fixtures.item("ring_iron")
		state.inventory.slots[1] = ring
		local move = validate({ action = "Move", seq = 1, rev = 0, from = 1, to = 2, itemId = ring.id })
		expectTrue((InventoryRequest.checkState(move, state, 0)), "current")
		expectTrue(InventoryRequest.apply(state, ctx, move).ok, "applied")
		-- The same request again (new seq, old revision) is stale.
		local again = validate({ action = "Move", seq = 2, rev = 0, from = 1, to = 2, itemId = ring.id })
		local ok, reason = InventoryRequest.checkState(again, state, 1)
		expectTrue(not ok, "stale")
		expectEqual(reason, "Stale")
		local wrongItem = validate({ action = "Move", seq = 3, rev = 1, from = 2, to = 3, itemId = "zz-9" })
		expectEqual(select(2, InventoryRequest.checkState(wrongItem, state, 2)), "Stale")
		local sync = validate({ action = "Sync", seq = 4, rev = 0 })
		expectTrue((InventoryRequest.checkState(sync, state, 3)), "sync ignores the revision")
	end)

	t:test("a repeated equip can never duplicate an item", function()
		local state, ctx = Fixtures.state(), Fixtures.context()
		local helmet = Fixtures.item("helmet_cap")
		state.inventory.slots[1] = helmet
		local lastSeq = 0
		for seq = 1, 10 do
			local request = validate({ action = "Equip", seq = seq, rev = 0, index = 1, itemId = helmet.id })
			local ok = InventoryRequest.checkState(request, state, lastSeq)
			if ok then
				lastSeq = seq
				InventoryRequest.apply(state, ctx, request)
			end
		end
		expectEqual(state.revision, 1, "applied once")
		expectEqual(#Loadout.itemIds(state), 1)
		expectTrue((Loadout.checkInvariants(state, ctx)), "invariants hold")
	end)

	t:test("rate limit: burst then refill", function()
		local now = 0
		local limiter = RateLimiter.new(config.RequestBurst, config.RequestsPerSecond, function()
			return now
		end)
		local key = {}
		local allowed = 0
		for _ = 1, 50 do
			if limiter:allow(key) then
				allowed += 1
			end
		end
		expectEqual(allowed, config.RequestBurst)
		now = 1
		expectTrue(limiter:allow(key), "refilled after one second")
	end)

	t:test("rejection codes have readable messages", function()
		expectEqual(InventoryMessages.text("InventoryFull"), "Inventory full")
		expectEqual(InventoryMessages.text("Level", 60), "Required Level 60")
		expectEqual(InventoryMessages.text("Strength", 40), "Requires 40 Strength")
		expectEqual(InventoryMessages.text("IncompatibleSlot"), "Incompatible equipment slot")
		expectEqual(InventoryMessages.text("WeaponConflict"), "Cannot equip this item with the current weapon")
		expectEqual(InventoryMessages.text("NoSuchCode"), "Action not possible")
		expectEqual(InventoryMessages.text(nil), "Action not possible")
	end)
end
