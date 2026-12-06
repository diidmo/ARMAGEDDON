--!strict
--[[
	InventoryMessages – short player-facing text for inventory / equipment rejection codes
	(P2.2). Pure Luau, unit-tested. Shared by the server reply and the client notification.
]]

local InventoryMessages = {}

local TEXT: { [string]: string } = {
	InventoryFull = "Inventory full",
	Level = "Required Level %s",
	Strength = "Requires %s Strength",
	Dexterity = "Requires %s Dexterity",
	Intelligence = "Requires %s Intelligence",
	IncompatibleSlot = "Incompatible equipment slot",
	WeaponConflict = "Cannot equip this item with the current weapon",
	WouldInvalidate = "%s would no longer meet its requirements",
	WingsSlot = "Wings are a separate progression – not an item slot",
	EmptySlot = "Nothing to move",
	SameSlot = "Already there",
	InvalidSlot = "Invalid slot",
	InvalidEquipmentSlot = "Invalid equipment slot",
	InvalidItem = "Invalid item",
	PreviewItem = "Preview items cannot be equipped",
	Stale = "Inventory changed – view refreshed",
	Duplicate = "Request already handled",
	Dead = "Cannot change equipment while dead",
	RateLimited = "Too many requests – slow down",
	NotReady = "Inventory not loaded yet",
	Malformed = "Invalid request",
	UnknownAction = "Invalid request",
	Requirements = "Requirements not met",
}

function InventoryMessages.text(code: string?, detail: any?): string
	local template = code and TEXT[code]
	if not template then
		return "Action not possible"
	end
	if string.find(template, "%%s") then
		return string.format(template, tostring(detail or "?"))
	end
	return template
end

return InventoryMessages
