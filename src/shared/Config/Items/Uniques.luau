--!strict
--[[
	Unique item definitions (P2.1: ONE data-only fixture for validation and serialization).
	The unique catalogue and special unique mechanics come in P2.5. Tiers T5 (common) … T0
	(rarest) – docs/ITEMIZATION_DESIGN.md §4. Values [Preliminary].

	Fields:
	  id           stable unique definition id
	  name         predefined display name
	  baseId       item base (Config/Items/Bases)
	  tier         unique tier 5 … 0
	  minItemLevel lowest item level that can generate it
	  mods         predefined modifiers; each has a stable id (never an array position),
	               display text and stat rolls { stat, op, scope, min, max, precision }
	  mechanics    reserved for future special mechanics (ids only – nothing implemented)
	  flavour      optional flavour text
]]

return {
	{
		id = "unique_dawnbreaker",
		name = "Dawnbreaker",
		baseId = "sword_rusted",
		tier = 5,
		minItemLevel = 1,
		mods = {
			{
				id = "physPct",
				text = "{1}% increased Physical Damage",
				stats = {
					{
						stat = "physicalDamage",
						op = "increased",
						scope = "Local",
						min = 0.4,
						max = 0.6,
						precision = 0.01,
					},
				},
			},
			{
				id = "addedHoly",
				text = "Adds {1} to {2} Holy Damage",
				stats = {
					{ stat = "holyDamageMin", op = "flat", scope = "Local", min = 2, max = 4, precision = 1 },
					{ stat = "holyDamageMax", op = "flat", scope = "Local", min = 6, max = 9, precision = 1 },
				},
			},
			{
				id = "lifeOnHit",
				text = "+{1} Life gained for each Enemy hit by Attacks",
				stats = {
					{ stat = "lifeOnHit", op = "flat", scope = "Global", min = 3, max = 5, precision = 1 },
				},
			},
		},
		mechanics = {}, -- future: e.g. "LightBurstOnKill" (not implemented)
		flavour = "The first light after the long night.",
	},
}
