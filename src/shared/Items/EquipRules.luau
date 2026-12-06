--!strict
--[[
	EquipRules – weapon / off-hand compatibility (P2.1 data rules only; equipping comes in
	P2.2). Pure Luau, unit-tested. Rules come from Config/Items/Items.Types:
	  - two-handed weapons occupy both weapon slots unless the off-hand type is listed in
	    offHandAllowed (Bow + Quiver)
	  - one-handed weapons allow Shield / Focus, and dual wielding when dualWield is set
	  - requiresMainHand restricts an off-hand type to specific main-hand types (Quiver → Bow)
	  - Wings are never an equipment slot
]]

local EquipRules = {}

function EquipRules.canUseSlot(config: any, typeId: string, slot: string): boolean
	local typeDef = config.Types[typeId]
	return typeDef ~= nil and table.find(typeDef.slots, slot) ~= nil and slot ~= config.WingsPanelSlot
end

-- mainType / offType: equipment type ids or nil (empty slot).
function EquipRules.isValidLoadout(config: any, mainType: string?, offType: string?): (boolean, string?)
	local main = mainType and config.Types[mainType]
	local off = offType and config.Types[offType]
	if mainType and not main then
		return false, "unknown main-hand type"
	end
	if offType and not off then
		return false, "unknown off-hand type"
	end
	if main and not EquipRules.canUseSlot(config, mainType :: string, "MainHand") then
		return false, mainType .. " cannot be used in the Main Hand"
	end
	if off and not EquipRules.canUseSlot(config, offType :: string, "OffHand") then
		return false, offType .. " cannot be used in the Off Hand"
	end
	if not off then
		return true, nil
	end
	if off.requiresMainHand and (not mainType or table.find(off.requiresMainHand, mainType) == nil) then
		return false, offType .. " requires " .. table.concat(off.requiresMainHand, " / ")
	end
	if not main then
		return true, nil
	end
	if off.hands == 1 then
		-- dual wielding: both must be one-handed and allow it
		if main.hands == 1 and main.dualWield and off.dualWield then
			return true, nil
		end
		return false, "dual wielding not allowed for this combination"
	end
	if table.find(main.offHandAllowed or {}, offType) ~= nil then
		return true, nil
	end
	if main.hands == 2 then
		return false, "two-handed weapons occupy both weapon slots"
	end
	return false, offType .. " cannot be used with " .. mainType
end

return EquipRules
