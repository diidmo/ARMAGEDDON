--!strict
--[[
	SpatialGrid – uniform 2D (X/Z) hash grid for fast "what is near here" queries.
	Pure Luau (plain numbers only) so it is unit-tested with Lune.

	Items are numbers (ids). Each item lives in exactly one cell (its centre); queries scan
	every cell overlapping the query circle, so callers must include the item radius in
	the query radius (or do an exact distance check on the results).
]]

local SpatialGrid = {}
SpatialGrid.__index = SpatialGrid

export type SpatialGrid = typeof(setmetatable(
	{} :: {
		cellSize: number,
		cells: { [number]: { [number]: boolean } },
		cellOf: { [number]: number },
		x: { [number]: number },
		z: { [number]: number },
		count: number,
	},
	SpatialGrid
))

-- Cell coordinates packed into one number key (supports +-2^20 cells per axis).
local OFFSET = 2 ^ 20
local WIDTH = 2 ^ 21

local function key(cx: number, cz: number): number
	return (cx + OFFSET) * WIDTH + (cz + OFFSET)
end

function SpatialGrid.new(cellSize: number): SpatialGrid
	assert(cellSize > 0, "cellSize must be > 0")
	return setmetatable({
		cellSize = cellSize,
		cells = {},
		cellOf = {},
		x = {},
		z = {},
		count = 0,
	}, SpatialGrid)
end

function SpatialGrid.cellKey(self: SpatialGrid, x: number, z: number): number
	return key(math.floor(x / self.cellSize), math.floor(z / self.cellSize))
end

-- Inserts or moves an item.
function SpatialGrid.update(self: SpatialGrid, id: number, x: number, z: number)
	local newKey = self:cellKey(x, z)
	local oldKey = self.cellOf[id]
	self.x[id] = x
	self.z[id] = z
	if oldKey == newKey then
		return
	end
	if oldKey then
		local oldCell = self.cells[oldKey]
		oldCell[id] = nil
		if next(oldCell) == nil then
			self.cells[oldKey] = nil
		end
	else
		self.count += 1
	end
	local cell = self.cells[newKey]
	if not cell then
		cell = {}
		self.cells[newKey] = cell
	end
	cell[id] = true
	self.cellOf[id] = newKey
end

function SpatialGrid.remove(self: SpatialGrid, id: number)
	local oldKey = self.cellOf[id]
	if not oldKey then
		return
	end
	local cell = self.cells[oldKey]
	cell[id] = nil
	if next(cell) == nil then
		self.cells[oldKey] = nil
	end
	self.cellOf[id] = nil
	self.x[id] = nil
	self.z[id] = nil
	self.count -= 1
end

function SpatialGrid.has(self: SpatialGrid, id: number): boolean
	return self.cellOf[id] ~= nil
end

--[[
	Calls callback(id, x, z) for every item whose stored centre is within radius of (x, z).
	Do not add or remove items from inside the callback.
]]
function SpatialGrid.query(
	self: SpatialGrid,
	x: number,
	z: number,
	radius: number,
	callback: (number, number, number) -> ()
)
	local size = self.cellSize
	local minX, maxX = math.floor((x - radius) / size), math.floor((x + radius) / size)
	local minZ, maxZ = math.floor((z - radius) / size), math.floor((z + radius) / size)
	local radiusSq = radius * radius
	local xs, zs = self.x, self.z
	for cx = minX, maxX do
		for cz = minZ, maxZ do
			local cell = self.cells[key(cx, cz)]
			if cell then
				for id in cell do
					local ix, iz = xs[id], zs[id]
					local dx, dz = ix - x, iz - z
					if dx * dx + dz * dz <= radiusSq then
						callback(id, ix, iz)
					end
				end
			end
		end
	end
end

return SpatialGrid
