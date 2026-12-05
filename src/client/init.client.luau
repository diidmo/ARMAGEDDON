--!strict
--[[
	Client bootstrap.
	Requires controllers in a fixed order, calls every Init() first, then every Start().
	Controllers are added from M1 onwards (CameraController, InputController, ...).
]]

local Players = game:GetService("Players")

local CONTROLLER_ORDER: { string } = {}

type Controller = {
	Init: (() -> ())?,
	Start: (() -> ())?,
}

local loaded: { { name: string, module: Controller } } = {}

for _, name in CONTROLLER_ORDER do
	local moduleScript = script:WaitForChild(name)
	assert(moduleScript:IsA("ModuleScript"), "Controller is not a ModuleScript: " .. name)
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
	print("[ARMAGEDDON] Controller started: " .. entry.name)
end

print(string.format("[ARMAGEDDON] Client ready for %s (%d controllers)", Players.LocalPlayer.Name, #loaded))
