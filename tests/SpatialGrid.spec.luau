--!strict
local SpatialGrid = require("../src/shared/Util/SpatialGrid")

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue

	local function collect(grid, x: number, z: number, radius: number): { [number]: boolean }
		local found = {}
		grid:query(x, z, radius, function(id)
			found[id] = true
		end)
		return found
	end

	t:test("query finds items inside the radius only", function()
		local grid = SpatialGrid.new(8)
		grid:update(1, 0, 0)
		grid:update(2, 5, 0)
		grid:update(3, 30, 30)
		grid:update(4, -7, -7)
		local found = collect(grid, 0, 0, 6)
		expectTrue(found[1] and found[2])
		expectEqual(found[3], nil)
		expectEqual(found[4], nil, "(-7,-7) is 9.9 away")
		expectEqual(grid.count, 4)
	end)

	t:test("moving and removing items keeps the grid consistent", function()
		local grid = SpatialGrid.new(8)
		grid:update(1, 0, 0)
		grid:update(1, 100, -100)
		expectEqual(collect(grid, 0, 0, 5)[1], nil)
		expectTrue(collect(grid, 100, -100, 1)[1])
		expectEqual(grid.count, 1)
		grid:remove(1)
		grid:remove(1) -- removing twice is harmless
		expectEqual(grid.count, 0)
		expectEqual(collect(grid, 100, -100, 50)[1], nil)
		expectEqual(next(grid.cells), nil, "empty cells are freed")
	end)

	t:test("queries spanning negative cells and cell borders", function()
		local grid = SpatialGrid.new(8)
		grid:update(1, -0.01, -0.01)
		grid:update(2, 7.99, 0)
		grid:update(3, -8.01, 0)
		local found = collect(grid, 0, 0, 8.02)
		expectTrue(found[1] and found[2] and found[3])
	end)

	t:test("matches a brute-force search on random data", function()
		local grid = SpatialGrid.new(6)
		-- Deterministic LCG (Lune has no Roblox Random).
		local seed = 42
		local function rand(min: number, max: number): number
			seed = (seed * 1103515245 + 12345) % 2147483648
			return min + (seed / 2147483648) * (max - min)
		end
		local xs, zs = {}, {}
		for id = 1, 300 do
			xs[id], zs[id] = rand(-100, 100), rand(-100, 100)
			grid:update(id, xs[id], zs[id])
		end
		for _ = 1, 20 do
			local qx, qz, r = rand(-100, 100), rand(-100, 100), rand(1, 25)
			local found = collect(grid, qx, qz, r)
			for id = 1, 300 do
				local inside = (xs[id] - qx) ^ 2 + (zs[id] - qz) ^ 2 <= r * r
				expectEqual(found[id] == true, inside, "id " .. id)
			end
		end
	end)
end
