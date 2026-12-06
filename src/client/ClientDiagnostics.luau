--!strict
--[[
	ClientDiagnostics – controller start-up status recorded by the client bootstrap
	(P2.2 input fix). Read by the Studio-only Input & Controllers diagnostics panel.

	Each controller is required, initialised and started inside pcall: a controller that fails
	is recorded here (phase + error) and the others still start, so one broken controller can
	no longer silently disable every shortcut handled by controllers after it.
]]

export type Entry = {
	name: string,
	required: boolean,
	initialized: boolean,
	started: boolean,
	failedPhase: string?,
	error: string?,
}

local ClientDiagnostics = {}

local entries: { Entry } = {}
local byName: { [string]: Entry } = {}

function ClientDiagnostics.entry(name: string): Entry
	local existing = byName[name]
	if existing then
		return existing
	end
	local created: Entry = { name = name, required = false, initialized = false, started = false }
	byName[name] = created
	table.insert(entries, created)
	return created
end

function ClientDiagnostics.fail(name: string, phase: string, err: any)
	local entry = ClientDiagnostics.entry(name)
	entry.failedPhase = phase
	entry.error = tostring(err)
end

function ClientDiagnostics.entries(): { Entry }
	local list = {}
	for _, entry in entries do
		table.insert(list, table.clone(entry))
	end
	return list
end

function ClientDiagnostics.failures(): number
	local count = 0
	for _, entry in entries do
		if entry.failedPhase then
			count += 1
		end
	end
	return count
end

return ClientDiagnostics
