--!strict
local EnemySnapshot = require("../src/shared/Util/EnemySnapshot")
local EnemyBrain = require("../src/server/Combat/EnemyBrain")
local Enemies = require("../src/shared/Config/Enemies")

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue

	local function near(a: number, b: number, tolerance: number): boolean
		return math.abs(a - b) <= tolerance
	end

	t:test("encode/decode round trip within quantization", function()
		local entries = {
			{ id = 1, x = 12.34, z = -56.78, yaw = 1.0, state = EnemySnapshot.States.Chasing },
			{ id = 4000000000, x = -99.99, z = 99.99, yaw = -2.5, state = EnemySnapshot.States.Windup },
		}
		local packet = EnemySnapshot.encode(77, entries)
		expectEqual(buffer.len(packet), 6 + 2 * 10)
		local decoded = {}
		local seq = EnemySnapshot.decode(packet, function(id, x, z, yaw, state)
			table.insert(decoded, { id = id, x = x, z = z, yaw = yaw, state = state })
		end)
		expectEqual(seq, 77)
		expectEqual(#decoded, 2)
		for i, entry in entries do
			local got = decoded[i]
			expectEqual(got.id, entry.id)
			expectTrue(near(got.x, entry.x, 1 / 32), "x")
			expectTrue(near(got.z, entry.z, 1 / 32), "z")
			local yawError = math.abs((got.yaw - entry.yaw + math.pi) % (2 * math.pi) - math.pi)
			expectTrue(yawError <= math.pi / 256 + 1e-9, "yaw")
			expectEqual(got.state, entry.state)
		end
	end)

	t:test("rejects malformed packets", function()
		local function count(packet: any): number?
			return EnemySnapshot.decode(packet, function() end)
		end
		expectEqual(count("not a buffer"), nil)
		expectEqual(count(buffer.create(3)), nil)
		local bad = buffer.create(6 + 10)
		buffer.writeu16(bad, 4, 5) -- claims 5 entries, has 1
		expectEqual(count(bad), nil)
	end)

	t:test("chunking keeps every packet under the unreliable limit", function()
		local max = Enemies.Simulation.MaxEntriesPerPacket
		expectTrue(EnemySnapshot.packetSize(max) <= 900)
		local entries = {}
		for id = 1, 401 do
			table.insert(entries, { id = id, x = id % 50, z = -id % 50, yaw = 0, state = 2 })
		end
		local packets = EnemySnapshot.encodeChunked(5, entries, max)
		expectEqual(#packets, math.ceil(401 / max))
		local seen = 0
		for _, packet in packets do
			expectTrue(buffer.len(packet) <= 900)
			EnemySnapshot.decode(packet, function()
				seen += 1
			end)
		end
		expectEqual(seen, 401)
	end)

	t:test("sequence comparison handles wrap-around", function()
		expectTrue(EnemySnapshot.isNewer(2, 1))
		expectEqual(EnemySnapshot.isNewer(1, 2), false)
		expectEqual(EnemySnapshot.isNewer(5, 5), false)
		expectTrue(EnemySnapshot.isNewer(3, 4294967295))
	end)

	t:test("client and server state codes match", function()
		for name, code in EnemyBrain.States do
			expectEqual(EnemySnapshot.States[name], code, name)
		end
		for name, code in EnemySnapshot.States do
			expectEqual(EnemyBrain.States[name], code, name)
		end
	end)
end
