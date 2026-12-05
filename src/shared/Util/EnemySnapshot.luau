--!strict
--[[
	EnemySnapshot – compact binary encoding of enemy positions for UnreliableRemoteEvent.
	Pure Luau (uses the `buffer` library) so it is unit-tested with Lune.

	Packet layout (little endian):
	  header  u32 sequence, u16 entryCount                      6 bytes
	  entry   u32 id, i16 x, i16 z, u8 yaw, u8 state            10 bytes each
	x/z are stored in 1/16 stud steps (range +-2047 studs, 0.0625 stud precision).
	yaw is 0..255 for 0..2*pi. Height is not sent: enemies walk on the arena floor.

	Unreliable packets can be lost or arrive out of order: clients keep the sequence of the
	newest data per enemy and ignore older entries. Packets are split so each stays under
	the unreliable payload limit (see Config/Enemies Simulation.MaxEntriesPerPacket).
]]

local EnemySnapshot = {}

EnemySnapshot.HEADER_SIZE = 6
EnemySnapshot.ENTRY_SIZE = 10
EnemySnapshot.POSITION_SCALE = 16
EnemySnapshot.MAX_COORDINATE = 32767 / 16

-- State codes shared by server and client.
EnemySnapshot.States = table.freeze({
	Spawning = 1,
	Chasing = 2,
	Windup = 3,
	Attacking = 4,
	Recovery = 5,
	Dead = 6,
	Idle = 7,
})

export type Entry = {
	id: number,
	x: number,
	z: number,
	yaw: number, -- radians
	state: number,
}

local TWO_PI = math.pi * 2

local function quantizePosition(value: number): number
	local q = math.floor(value * EnemySnapshot.POSITION_SCALE + 0.5)
	return math.clamp(q, -32767, 32767)
end

function EnemySnapshot.quantizeYaw(yaw: number): number
	local normalized = yaw % TWO_PI
	return math.floor(normalized / TWO_PI * 256 + 0.5) % 256
end

function EnemySnapshot.packetSize(count: number): number
	return EnemySnapshot.HEADER_SIZE + count * EnemySnapshot.ENTRY_SIZE
end

-- Encodes entries[first .. first + count - 1] into one packet.
function EnemySnapshot.encode(sequence: number, entries: { Entry }, first: number?, count: number?): buffer
	local startIndex = first or 1
	local n = count or (#entries - startIndex + 1)
	local packet = buffer.create(EnemySnapshot.packetSize(n))
	buffer.writeu32(packet, 0, sequence % 4294967296)
	buffer.writeu16(packet, 4, n)
	local offset = EnemySnapshot.HEADER_SIZE
	for i = startIndex, startIndex + n - 1 do
		local entry = entries[i]
		buffer.writeu32(packet, offset, entry.id)
		buffer.writei16(packet, offset + 4, quantizePosition(entry.x))
		buffer.writei16(packet, offset + 6, quantizePosition(entry.z))
		buffer.writeu8(packet, offset + 8, EnemySnapshot.quantizeYaw(entry.yaw))
		buffer.writeu8(packet, offset + 9, entry.state)
		offset += EnemySnapshot.ENTRY_SIZE
	end
	return packet
end

--[[
	Decodes a packet, calling onEntry(id, x, z, yaw, state) per entry.
	Returns the sequence, or nil if the packet is malformed (wrong type or size).
]]
function EnemySnapshot.decode(packet: any, onEntry: (number, number, number, number, number) -> ()): number?
	if type(packet) ~= "buffer" then
		return nil
	end
	local length = buffer.len(packet)
	if length < EnemySnapshot.HEADER_SIZE then
		return nil
	end
	local sequence = buffer.readu32(packet, 0)
	local count = buffer.readu16(packet, 4)
	if length ~= EnemySnapshot.packetSize(count) then
		return nil
	end
	local scale = EnemySnapshot.POSITION_SCALE
	local offset = EnemySnapshot.HEADER_SIZE
	for _ = 1, count do
		local id = buffer.readu32(packet, offset)
		local x = buffer.readi16(packet, offset + 4) / scale
		local z = buffer.readi16(packet, offset + 6) / scale
		local yaw = buffer.readu8(packet, offset + 8) / 256 * TWO_PI
		local state = buffer.readu8(packet, offset + 9)
		onEntry(id, x, z, yaw, state)
		offset += EnemySnapshot.ENTRY_SIZE
	end
	return sequence
end

-- Splits entries into packets of at most maxPerPacket entries. Returns the packets.
function EnemySnapshot.encodeChunked(sequence: number, entries: { Entry }, maxPerPacket: number): { buffer }
	local packets = {}
	local index = 1
	while index <= #entries do
		local n = math.min(maxPerPacket, #entries - index + 1)
		table.insert(packets, EnemySnapshot.encode(sequence, entries, index, n))
		index += n
	end
	return packets
end

-- True if sequence a is newer than b (handles u32 wrap-around).
function EnemySnapshot.isNewer(a: number, b: number): boolean
	local diff = (a - b) % 4294967296
	return diff ~= 0 and diff < 2147483648
end

return EnemySnapshot
