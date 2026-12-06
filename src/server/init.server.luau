--!strict
--[[
	Server bootstrap.
	Requires services in a fixed order, calls every Init() first, then every Start().
	Add new services to SERVICE_ORDER only when a milestone needs them.
]]

local Services = script:WaitForChild("Services")

local SERVICE_ORDER = {
	"PlayerDataService",
	"CharacterService",
	"MovementService", -- dodge + server movement validation (M7)
	"ArenaService", -- builds the Infernal Arena in Init (before anything spawns)
	"ProjectileService",
	"BeamService",
	"CombatService",
	"EnemyService",
	"BossService", -- M8: boss brain, attacks, phases, summons (before WaveService)
	"WaveService",
	"ProgressionService", -- XP from eligible kills, attribute allocation (M6)
	"TrainingDummyService", -- inert outside Studio
	"ItemService", -- P2.1: item definitions + server-authoritative generation (no remotes)
	"ItemDevService", -- P2.1: Studio-only Item Inspector backend (registers with DevService)
	"InventoryService", -- P2.2: server-authoritative inventory + equipment (stats provider)
	"InventoryDevService", -- P2.2: Studio-only inventory tools (registers with DevService)
	"PerfService", -- M10: Studio-only server performance sampling
	"BenchmarkService", -- M10: Studio-only benchmarks + lifecycle test (registers dev commands)
	"DevService", -- inert outside Studio
}

type Service = {
	Init: (() -> ())?,
	Start: (() -> ())?,
}

local loaded: { { name: string, module: Service } } = {}

for _, name in SERVICE_ORDER do
	local moduleScript = Services:FindFirstChild(name)
	assert(moduleScript and moduleScript:IsA("ModuleScript"), "Missing service module: " .. name)
	table.insert(loaded, { name = name, module = require(moduleScript) :: any })
end

for _, entry in loaded do
	if entry.module.Init then
		entry.module.Init()
	end
end

for _, entry in loaded do
	if entry.module.Start then
		entry.module.Start()
	end
	print("[ARMAGEDDON] Service started: " .. entry.name)
end

print(string.format("[ARMAGEDDON] Server ready (%d services)", #loaded))
