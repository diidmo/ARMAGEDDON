--!strict
--[[
	InputDiagnosticsController – STUDIO ONLY "Input & Controllers" panel in the developer
	dashboard (Diagnostics tab), added with the P2.2 keyboard fix.

	Shows, live:
	  - every client controller: required / initialised / started, or the phase and error it
	    failed in (ClientDiagnostics, filled by the bootstrap)
	  - every UI hotkey (Config/Hotkeys): bound?, presses received, last decision and reason
	    (handled / ignored while typing / callback error)
	  - other ContextActionService actions that bind a hotkey key (e.g. Roblox's default camera
	    on I and O) – the reason UserInputService reports those keys as gameProcessed
	"Print Report" writes the same information to Output. At start-up the conflicts are also
	printed once (Studio only).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local HotkeyRules = require(ReplicatedStorage.Shared.Util.HotkeyRules)
local ClientDiagnostics = require(script.Parent.Parent.ClientDiagnostics)
local UIKit = require(script.Parent.Parent.UI.UIKit)
local DevPanelController = require(script.Parent.DevPanelController)
local InputController = require(script.Parent.InputController)

local Theme = UIKit.Theme
local C = Theme.Colors

local InputDiagnosticsController = {}

local function reportLines(): { string }
	local lines = { "Controllers:" }
	for _, entry in ClientDiagnostics.entries() do
		local state = if entry.failedPhase
			then string.format("FAILED in %s: %s", entry.failedPhase, string.split(entry.error or "", "\n")[1])
			elseif entry.started then "started"
			elseif entry.initialized then "initialised (not started)"
			else "not loaded"
		table.insert(lines, string.format("  %-28s %s", entry.name, state))
	end
	table.insert(lines, "Hotkeys:")
	for _, status in InputController.GetHotkeyStatus() do
		local last = if status.lastResult
			then (HotkeyRules.Reasons[status.lastResult] or status.lastResult)
			else "no press received yet"
		table.insert(
			lines,
			string.format(
				"  %-3s %-15s %s · presses %d · last: %s%s",
				status.key,
				status.id,
				if status.bound then "bound" else "NOT BOUND",
				status.presses,
				last,
				if status.error then " · error: " .. status.error else ""
			)
		)
	end
	local conflicts = InputController.GetHotkeyConflicts()
	table.insert(lines, "Other ContextActionService bindings on hotkey keys:")
	if #conflicts == 0 then
		table.insert(lines, "  none")
	end
	for _, conflict in conflicts do
		table.insert(
			lines,
			string.format(
				"  %s (%s) also bound by '%s' (priority %s) – UserInputService reports it as gameProcessed; the hotkey binding has priority over it",
				conflict.key,
				conflict.hotkey,
				conflict.action,
				tostring(conflict.priority)
			)
		)
	end
	return lines
end

local function buildPanel(parent: Frame, context: any)
	local text =
		UIKit.label(parent, "", { wrap = true, font = Theme.Fonts.Mono, size = Theme.TextSize.Small, order = 1 })
	text.RichText = false
	text.TextColor3 = C.TextMuted
	local function refresh()
		text.Text = table.concat(reportLines(), "\n")
	end
	UIKit.button(parent, "Print Report", {
		order = 2,
		width = UDim.new(0, 140),
		tooltip = "Controller status, hotkeys and binding conflicts → Output",
		onClick = function()
			refresh()
			print("[InputDiagnostics]\n" .. table.concat(reportLines(), "\n"))
			context.feedback("Input report printed to Output", "success")
		end,
	})
	refresh()
	task.spawn(function()
		while parent.Parent do
			task.wait(1)
			if parent.Visible ~= false then
				refresh()
			end
		end
	end)
end

function InputDiagnosticsController.Init()
	if not RunService:IsStudio() then
		return
	end
	DevPanelController.RegisterPanel("Diagnostics", "Input & Controllers", 1, buildPanel)
end

function InputDiagnosticsController.Start()
	if not RunService:IsStudio() then
		return
	end
	-- PlayerModule binds its camera keys shortly after start; report once a few seconds in.
	task.delay(3, function()
		local conflicts = InputController.GetHotkeyConflicts()
		local failures = ClientDiagnostics.failures()
		local missing = {}
		for _, status in InputController.GetHotkeyStatus() do
			if not status.bound then
				table.insert(missing, status.id)
			end
		end
		local parts = {}
		for _, conflict in conflicts do
			table.insert(parts, string.format("%s also bound by %s", conflict.key, conflict.action))
		end
		print(
			string.format(
				"[InputDiagnostics] %d hotkeys bound%s; %d controller failure(s); %s",
				#InputController.GetHotkeyStatus() - #missing,
				if #missing > 0 then " (NOT bound: " .. table.concat(missing, ", ") .. ")" else "",
				failures,
				if #parts > 0
					then "engine bindings (handled by hotkey priority): " .. table.concat(parts, "; ")
					else "no conflicting bindings"
			)
		)
	end)
end

return InputDiagnosticsController
