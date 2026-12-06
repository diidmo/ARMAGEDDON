--!strict
--[[
	HotkeyRules – pure decisions for UI keyboard shortcuts (P2.2 input fix). Unit-tested.

	decide(state, typing)  what InputController does with one ContextActionService callback:
	  "Handled"        key pressed, nobody typing → run the action, sink the input
	  "IgnoredTyping"  a TextBox or the chat bar has focus → pass it on (typing "i" in chat
	                   never opens the inventory)
	  "IgnoredState"   key release / other states → pass it on, do nothing
	conflicts(bound, hotkeys, ownPrefix)
	  other ContextActionService actions that bind a hotkey key (Studio diagnostics):
	  bound = { [actionName] = { keys = { "I", ... }, priority = number? } }
]]

local HotkeyRules = {}

function HotkeyRules.decide(state: string, typing: boolean): string
	if state ~= "Begin" then
		return "IgnoredState"
	end
	if typing then
		return "IgnoredTyping"
	end
	return "Handled"
end

HotkeyRules.Reasons = table.freeze({
	Handled = "handled",
	IgnoredTyping = "ignored – a text box or the chat bar has keyboard focus",
	IgnoredState = "ignored – not a key press",
})

export type Conflict = { key: string, hotkey: string, action: string, priority: number? }

function HotkeyRules.conflicts(
	bound: { [string]: { keys: { string }, priority: number? } },
	hotkeys: { { id: string, key: string } },
	ownPrefix: string
): { Conflict }
	local out: { Conflict } = {}
	for action, info in bound do
		if string.sub(action, 1, #ownPrefix) ~= ownPrefix then
			for _, hotkey in hotkeys do
				if table.find(info.keys, hotkey.key) then
					table.insert(
						out,
						{ key = hotkey.key, hotkey = hotkey.id, action = action, priority = info.priority }
					)
				end
			end
		end
	end
	table.sort(out, function(a, b)
		if a.key ~= b.key then
			return a.key < b.key
		end
		return a.action < b.action
	end)
	return out
end

return HotkeyRules
