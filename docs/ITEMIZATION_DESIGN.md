# ARMAGEDDON – Itemization and Rune Design

> **Status:** sections 1–9 are the design written in M9 (2026-12-06). **Section 10 describes the P2.1 Item Foundation, which is implemented in code** (item data, generation, local calculation, validation, serialization, Studio Item Inspector) – but no drops, inventory, equipping, crafting, trading, runes or wings exist yet. Outside §10 nothing is implemented. It describes the planned Phase 2+ systems so that Phase 1 code (especially `SkillResolver`) keeps the right shape. Every number, modifier, drop weight and socket unlock below is **[Preliminary]** and will be tuned during implementation. Tags follow `GAME_DESIGN.md`: **[Approved]**, **[Preliminary]**, **[Open]**.

## 1. Goals [Approved]

- Loot must constantly offer upgrades; rare drops must feel exciting.
- **Build diversity:** several viable builds per class; no single mandatory item or rune.
- **Perfectly crafted rares stay competitive.** A well-rolled or carefully crafted rare should be able to match or beat uniques in raw numbers. Uniques compete through *mechanics*, not by making rares obsolete.
- **Chase items exist but are not requirements.** The rarest items (T0) are build-defining highlights; content must be clearable without them.
- Server-generated items and runes, secure ownership (GAME_DESIGN §12 loot requirements).

## 2. The tier scale T5–T0 [Approved structure]

One shared scale for **uniques** and **runes**, from most common to rarest:

| Tier | Rune name | Unique tier meaning | Rarity (relative, [Preliminary]) |
|---|---|---|---|
| T5 | **Lesser Rune** | useful mechanics, levelling-friendly; never trivialises endgame | common |
| T4 | **Empowered Rune** | stronger mechanics, early endgame | uncommon |
| T3 | **Greater Rune** | solid endgame mechanics | rare |
| T2 | **Exalted Rune** | strong build pieces | very rare |
| T1 | **Celestial Rune** | near-chase, defines strong builds | extremely rare |
| T0 | **Divine Rune** | exceptionally rare, powerful, build-defining | legendary |

**Naming rule [Approved]:** only **T0** runes are called **Divine Runes**. Lower tiers are never "Divine". (Earlier drafts used "Divine Runes" for all runes; that usage is retired.)

## 3. Runes [Approved concept, values Preliminary]

Runes are support modifiers in the spirit of support gems.

- **Runes socket directly into skills** – not into equipment. Each learned skill has its own rune sockets.
- A socketed rune adds modifiers to *that skill only*. All sources (skill level, skill tree, passives, equipment, uniques, runes) produce modifiers that the single server-side `SkillResolver` combines (architecture rule approved in M5). Runes never rewrite a skill.
- Rune effects come in three kinds:
  1. **Numeric** – e.g. increased damage, increased area of effect, cooldown recovery.
  2. **Structural** – e.g. additional targets, additional projectiles, chains, pierce, extra strikes.
  3. **Behavioural** (mostly T1–T0) – e.g. on-kill triggered beams, converting a projectile into a beam, leaving consecrated ground.
- Higher tiers of the same rune have larger values and may add a secondary effect. T0 Divine Runes add effects that change how a build plays.

### 3.1 Socket unlocks [Preliminary]

| Skill sockets | Unlocked by (draft) |
|---|---|
| 1 | learning the skill |
| 2 | skill level 5 |
| 3 | skill level 10 |
| 4 | skill-tree node or late campaign reward |
| 5 | endgame (Abyss) progression |

[Open] whether socket counts differ per skill, whether some skills accept only certain rune kinds, and whether duplicate runes on one skill are allowed (current preference: no duplicates of the same rune family).

### 3.2 Example runes (illustrative only)

Values per tier T5 → T0, all [Preliminary]:

| Rune family | Kind | T5 | T4 | T3 | T2 | T1 | T0 (Divine Rune) |
|---|---|---|---|---|---|---|---|
| Rune of Wrath | increased damage | 15% | 20% | 26% | 32% | 40% | 50% + 10% more damage |
| Rune of Reach | increased area of effect | 15% | 20% | 25% | 32% | 40% | 50% + splash ignores the primary-target exclusion |
| Rune of Multitude | additional targets | +1 | +1 | +1 | +2 | +2 | +3, each beam 10% less damage |
| Rune of Swiftness | cooldown recovery | 8% | 11% | 14% | 18% | 22% | 28% |
| Rune of Echoes | additional strike | – | – | 20% chance | 30% chance | 40% chance | strikes twice; the second strike targets a different enemy |
| Rune of Judgment (T1–T0 only) | on-kill trigger | – | – | – | – | 15% chance to trigger a beam on kill | every kill triggers a beam (internal cooldown 0.5 s) |

These map onto modifier kinds the resolver already plans (GAME_DESIGN §7): additional targets, increased AoE, splash, increased/more damage, cooldown recovery, additional strikes, triggered behaviour.

## 4. Uniques [Approved concept, values Preliminary]

- Every unique has a tier T5–T0. The tier sets its drop rarity and the strength of its special mechanic, not just bigger numbers.
- **T5 uniques:** useful, often levelling or build-enabling mechanics (e.g. "Holy Bolt pierces one additional enemy"). They must not trivialise endgame content.
- **T3–T2 uniques:** strong build pieces with trade-offs.
- **T0 uniques:** exceptionally rare, powerful and build-defining (e.g. *Heaven's Wrath*: lightning skills chain five additional times). They are chase items; balance must keep content clearable without them.
- Uniques may roll lower raw stats than a perfect rare in the same slot; their value is the mechanic.

## 5. Rares and crafting [Approved principle, values Preliminary]

- Rares (3–6 affixes) are the backbone of equipment. A **perfectly crafted rare** (top-tier affixes, targeted crafting) should stay competitive with T2–T0 uniques on raw stats.
- Affixes have their own modifier tiers. **P2.1 decision:** ordinary affixes use **T5–T1 only** (T1 best); **T0 is reserved** for uniques/runes and is never rolled on an ordinary affix (§10.6).
- Crafting currencies and methods are [Open] (GAME_DESIGN §14).

## 6. Drop weights [Preliminary draft, untuned]

Relative weights among unique/rune drops of an eligible area level (for orientation only):

| Tier | Weight |
|---|---|
| T5 | 1000 |
| T4 | 400 |
| T3 | 120 |
| T2 | 30 |
| T1 | 6 |
| T0 | 1 |

Higher tiers may require a minimum area / monster level (draft: T3 from level 40, T2 from 70, T1 from 100, T0 from 150 or Abyss only). Boss-specific uniques may override weights. All [Preliminary].

## 7. Relationship to Phase 1 code

- `Server/Combat/SkillResolver` (M5) already separates base skill definitions from resolved parameters and supports additional targets, increased AoE (√ area rule), splash points/increased splash and increased/more damage. Runes will be another modifier *source* feeding the same resolver.
- `Shared/Data/SaveSchema` will need per-skill socket arrays and item/rune instances with server-generated ids (Phase 3 / Phase 8 persistence).
- P2.1 added the item foundation (§10). No rune or socket code exists yet; uniques exist only as a data fixture.

## 8. Open questions [Open]

- Final rune list per class; class-restricted runes?
- Socket counts per skill and unlock sources; rune removal cost.
- Rune acquisition (drops only, crafting, vendor recipes?), rune levels/quality.
- Stacking rules (same family on several skills is fine; same family twice on one skill?).
- Whether the item rarity "Divine" (GAME_DESIGN §12) stays as a separate rarity, merges into T0 uniques, or is renamed to avoid confusion with T0 Divine Runes. **P2.1 implements only Normal / Magic / Rare / Unique; "Divine" is not an implemented rarity.**
- ~~Affix tier naming~~ – resolved in P2.1: affix tiers T5–T1, T0 reserved (§10.6).
- Trade and SSF rules for T0 items.

## 9. Wings – Celestial Ascension (separate system) [Approved 2026-12-06]

Wings are **not** part of ordinary itemization. Full design: [WING_PROGRESSION_DESIGN.md](WING_PROGRESSION_DESIGN.md). This decision supersedes every earlier proposal involving randomly dropped wing equipment, wing affixes, tradable wings and enchantment transfers.

- Every character has a permanent pair of wings in its own equipment-panel slot; wings are not inventory items.
- Wings never drop, cannot be traded, sold, discarded, destroyed or replaced by random equipment, and have no random affixes. They are excluded from item generation, inventory, crafting, unique drop pools and the drop weights in §6.
- Progression: tiers T5 Awakened → T4 Guardian → T3 Seraphic → T2 Exalted → T1 Celestial → T0 **Divine Wings**, each +0 to +9, upgraded with gold and account-bound materials. Stats come only from tier and enchantment level.
- The T5–T0 scale mirrors uniques and runes; as with runes, only **T0** is called **Divine**.
- The unique/rune hierarchy in §2–§6 is unchanged.

## 10. P2.1 Item Foundation [Implemented 2026-12-06 – awaiting owner testing; all values Preliminary]

Code: `src/shared/Config/Items/*` (data), `src/shared/Items/*` (pure logic, Lune-tested), `src/server/Services/ItemService.luau`, `ItemDevService.luau` (Studio only), `src/client/Controllers/ItemInspectorController.luau` (Studio only). Not in scope: inventory, equipping, drops, loot filters, crafting, trading, runes, passive trees, wings (P2.2–P2.9).

### 10.1 Concepts

| Concept | Meaning |
|---|---|
| **Item definition data** | Config tables: stats (`Stats.luau`), slots/types/categories/rarities (`Items.luau`), bases (`Bases.luau`), affix families (`Affixes.luau`), uniques (`Uniques.luau`). `ItemDb.build` validates and freezes them at startup. |
| **Base** | A concrete item type with level requirement, attribute requirements, base damage/speed/crit or defences, implicits, tags, minimum item level and drop weight. **40 bases.** |
| **Instance** | A generated item: `{ schema, id, baseId, rarity, itemLevel, quality, origin, implicits, prefixes, suffixes, uniqueId?, uniqueMods?, name? }`. Each mod stores `{ id, values }` – the rolled numbers, never a reroll seed. |
| **Unique id** | Server-generated `token-counter` (lower-case base 36, ≤ 40 characters). Never accepted from the client. |
| **Item level** | 1–255. Gates which bases (`minItemLevel`) and affix tiers (`ilvl`) can roll. It does **not** set the requirement on its own. |
| **Requirement** | `level = max(base.level, floor(highest rolled affix tier ilvl × 0.6))`; attribute requirements from the base. |
| **Quality** | 0–20 %. Increases the category's quality target locally (weapons: physical damage; armour pieces and shields: armour and evasion; others: none). |
| **Origin** | `Dev` (Inspector preview), `Drop`, `Test`. Dev items never enter an inventory or a future economy. |

### 10.2 Slots

Ten equipment slots: Helmet, Body Armour, Gloves, Boots, Main Hand, Off Hand, Amulet, Ring 1, Ring 2, Belt. The equipment panel additionally has a **Wings panel slot** (11 panel slots in `Items.PanelSlots`) which is **never** an item slot: no base, type, affix or unique may carry the Wings tag (validated by `ItemDb`). `EquipRules` checks slot/type compatibility (two-handers block the off hand; Bow allows only a Quiver; one-handers allow Shield/Focus; dual wield for allowed types; Sceptre cannot dual wield). Equipping itself is P2.2.

### 10.3 Categories and affix capacity

| Category | Class | Max prefixes | Max suffixes | Quality affects |
|---|---|---|---|---|
| One-hand weapon | Weapon | 3 | 3 | physical damage |
| Two-hand weapon | Weapon | 4 | 4 | physical damage |
| Shield | Off hand | 3 | 3 | armour, evasion |
| Focus | Off hand | 2 | 3 | – |
| Quiver | Off hand | 2 | 3 | – |
| Helmet / Gloves / Boots | Armour | 3 | 3 | armour, evasion |
| Body armour | Armour | 4 | 4 | armour, evasion |
| Belt / Amulet | Accessory | 3 | 3 | – |
| Ring | Accessory | 2 | 2 | – |

### 10.4 Rarities

| Rarity | Implemented rule |
|---|---|
| Normal | Implicits only. |
| Magic | 1 prefix and/or 1 suffix (50 % chance of two affixes). Name: `<prefix name> <base> <suffix name>`. |
| Rare | At least 3 affixes, count weighted 3:40, 4:35, 5:15, 6:7, 7:2, 8:1, capped by the category capacity. Random two-word name per class. |
| Unique | Hand-made fixed mods on a fixed base, tier T5–T0. Only generated when explicitly forced (Inspector); no unique drop pool yet. One fixture: **Dawnbreaker** (T5, Rusted Sword). |

If a Magic/Rare roll finds no eligible affixes (very low item level, small pool) the item falls back to Normal; if fewer affixes are available than requested, the item is generated with what fits and `info.exhausted` is set.

### 10.5 Damage types, defences and stats

- Damage types: **Physical, Fire, Cold, Lightning, Holy, Chaos** (Fire/Cold/Lightning are elemental). **Poison is an ailment** (from Physical/Chaos), not a damage type. Other ailments reserved: Bleed, Ignite, Chill, Freeze, Shock.
- Defences: armour, evasion, block, spell suppression, resistances (Fire/Cold/Lightning/Holy/Chaos). **No Energy Shield. No Physical Resistance.** Resistance cap **75 %** (hard maximum 90 % with +max resistance).
- Each stat has a status: **Active** (the stat already exists in Phase 1 character/combat code, e.g. spell damage, attack speed, life, mana, regeneration, attributes – it will take effect once items can be equipped) or **Reserved** (defined and shown on items, no Phase 1 counterpart yet). The Inspector marks reserved stats.

### 10.6 Affixes

- **35 families, 170 tiers** (16 prefix families, 19 suffix families). Each family: id, kind (Prefix/Suffix), optional **modifier group** (only one affix per group on an item) and conflicts, allowed categories, required/excluded base tags, **modifier tags** (e.g. physical, attack, caster, life, defence, resistance), stats with operation and scope (local/global), and tiers.
- **Tiers T5 (weakest, most common) … T1 (strongest, rarest).** T0 is never valid for an ordinary affix (validated at build time). A tier has a minimum item level and a weight.
- Hybrid affix example: *LocalPhysicalAccuracy* (increased local physical damage + accuracy, T5–T2).
- Full tier tables: BALANCE.md → Items.

### 10.7 Weighted generation

1. Choose rarity by weights (Normal 60 / Magic 30 / Rare 10), optionally shifted by `increasedRarity` (Magic/Rare scaled up). Forced rarity / base / unique are Inspector options.
2. Choose a base among bases with `minItemLevel ≤ itemLevel` (optionally restricted by category/type), weighted by `weight` × optional multipliers.
3. Roll implicits.
4. Build the affix pool: family allows the category, tags pass, not already present, group/conflict free, tier `ilvl ≤ itemLevel`. Weighted pick over all eligible tiers (`tierWeightMultipliers` can bias tiers).
5. Fill prefixes/suffixes up to the rolled count and the capacity.
6. Roll each value uniformly within its range, rounded to the stat precision.

All randomness goes through `Shared/Items/Rng` (seedable for tests; the server uses `Random.new()`). The server validates every generated item before returning it.

### 10.8 Local calculation (exact)

For each local stat target on the item (physical/elemental damage min and max, attack speed, crit chance, armour, evasion, block):

```
quality  = item.quality / 100              (only for the category's quality targets)
flat     = sum of local flat mods for the target
inc      = sum of local increased − reduced (fractions)
more     = product of (1 + more) × (1 − less)
final    = round( ((base × (1 + quality)) + flat) × max(0, 1 + inc) × more )
```

- Damage, armour and evasion round to the nearest whole number. **Attacks per second** and **crit chance** use `base × (1 + Σ increased local) × more` with **no quality**, rounded to 0.01 APS and 0.01 % crit. **Block chance** = base + Σ flat local points.
- Quality never scales flat added values, explicit modifiers or unique mechanics.
- Added flat damage pairs add to min and max separately; min is clamped to ≤ max.
- Local modifiers are never added to the global list (nothing counts twice).
- DPS = average(min, max) × attacks per second, per damage type; physical, elemental and total DPS shown separately.
- Global mods (e.g. max life, resistances, spell damage) are **not** applied on the item; they are listed as contributions for `StatAggregator`.

### 10.9 Global aggregation

`StatAggregator.aggregate(sources)` sums contributions from the sources **Base, Attributes, Items, Runes, Passives, Wings, Effects** with the same flat / increased / reduced / more / less operations, and caps resistances at 75 % (+max resistance up to 90 %). **P2.2:** the *Items* source is connected for the functional subset in §12.7; the other sources stay empty until their milestones (P2.9 Build Integration).

### 10.10 Validation and serialization

- `ItemValidate.validate(db, item)` checks schema, id format, base existence, rarity rules, item level and quality ranges, affix counts versus capacity, every mod exists/is allowed/has in-range values with correct precision, tier ilvl ≤ item level, groups/conflicts, uniques' fixed mods, name length. It returns machine-readable problem codes.
- `ItemSerialize` writes a plain versioned table (`schema = 1`); `deserialize` copies with limits (depth 4, 256 values, strings ≤ 64), runs migrations in order (rejecting negative or future versions), then validates. **Loading never rerolls**: stored values are used as is; invalid data is rejected, not repaired.

### 10.11 Uniques

Data shape: id, name, base, tier (T5–T0), minItemLevel, fixed mods with ranges, `mechanics` (empty list – special mechanics come in P2.5), flavour text. The only fixture is *Dawnbreaker* (40–60 % increased physical damage, adds 2–4 to 6–9 holy damage, 3–5 life on hit). The Phase 1 example uniques in GAME_DESIGN §12 remain illustrative.

### 10.12 Studio Item Inspector

In the developer dashboard (F4 → *Items & Equipment*). Parameters: item level (presets 1/20/40/60/100/150/200/255), rarity, category, base, unique, quality. Ten actions: Generate Item, Generate Another, Generate 100, Generate 1,000 (aggregate statistics only), Inspect Item (tiers, ranges, groups, ids), Print Item Data (tooltip text + serialized data to Output), Print Statistics (last batch, printed once), Validate Item, Serialize Round Trip, Clear Preview. Batches never print one line per item. Previews are server-generated, origin `Dev`, held per player in memory, never granted. The RemoteFunction exists only in Studio (`RunService:IsStudio()`), is rate-limited and validates every field (`ItemDevRequest`). There is **no production item-generation remote**.

### 10.13 Known limitations (P2.1)

- No inventory, equipping, drops, crafting, trading, persistence of items (P2.2+). Items therefore have **no gameplay effect** yet. *(Superseded by P2.2: inventory and equipping exist, see §12.)*
- Reserved stats have no combat effect; damage type conversion, ailments and crit formula are not implemented.
- Item icons and 3D models are placeholders (`visual.icon = ""`); see ART_DIRECTION.md.
- Only one unique fixture; no unique mechanics.
- Requirement factor, weights, ranges and capacities are first-pass values, untested in play.

## 11. Proposed wing defaults (spec §22) [Proposal – not approved, not implemented]

Recorded from the P2.1 specification as **proposals for the Celestial Ascension milestone (P2.8)**; they do not change WING_PROGRESSION_DESIGN.md and must be confirmed by the owner before implementation:

- New characters start at **T5 Awakened Wings +0**.
- Enchanting (+0 → +9) uses RNG.
- **Ascension is guaranteed** once all requirements are met (no failure roll).
- Wing progression is stored **per character**.
- Trade and SSF characters have **separate material balances**.
- Upgrades happen at a **Celestial Forge** in the future hub (Celestial Sanctuary).

## 12. P2.2 Inventory & Equipment [Implemented 2026-12-06 – not tested in Studio; all values Preliminary]

Open the window with **I** or the **INVENTORY [I]** button at the top right of the HUD. Code: `src/shared/Config/Inventory.luau`, `src/shared/Inventory/*` (pure, Lune-tested), `src/server/Services/InventoryService.luau`, `InventoryDevService.luau` (Studio only), `src/client/Controllers/InventoryController.luau`. Not in scope: drops/pickup, loot filters, currencies, crafting, trading, stash, vendors, DataStore persistence, unique mechanics, runes, passives, Celestial Ascension, art pass.

### 12.1 Inventory

- **60 slots** per character (`Config/Inventory.Capacity`), one item per slot, **no stacking**, shown as a 6 × 10 grid. Capacity is stored in the save (future expansions; bounded 60–240).
- Operations (`Inventory`): add (first empty or a given slot), remove, move (swap when the target is occupied), first empty, find by instance id, count / free count, snapshot.
- **Ownership invariant:** every item instance exists in exactly one place – one inventory slot *or* one equipment slot of one player. `Loadout.checkInvariants` verifies it (duplicate ids, items in two places, invalid slots, preview items, invalid items); the server also keeps a global owner registry (instance id → player).

### 12.2 Equipment

Ten item slots (Main Hand, Off Hand, Helmet, Body Armour, Gloves, Boots, Belt, Amulet, Ring 1, Ring 2) plus the **Wings panel placeholder** (never an item slot, not interactive). Every operation is one **atomic transaction** (`Loadout`): it works on copies of the slot maps, checks everything, and only then commits both maps and increments the revision once – a failed operation changes nothing. Displaced items always go back to the inventory; if there is not enough space the whole operation is rejected ("Inventory full"). No item is ever destroyed by equipping.

- **Default slot (right-click):** the type's first slot. **Rings:** the first empty ring slot; if both are occupied the item replaces **Ring 1** (`RingReplaceSlot`, documented rule). **One-handers** go to Main Hand; drag one onto Off Hand to dual-wield.
- **Weapons:** two-handers occupy both hands (an incompatible off-hand item is displaced into the inventory); Bow + Quiver allowed; Shield and Focus only with one-handers (or an empty main hand); dual wield only for types that allow it (Sceptre cannot); **no dual-wield bonuses**. Unequipping a Bow also returns its Quiver if space allows.
- **Swaps** between equipment slots (e.g. Ring 1 ↔ Ring 2, Main Hand ↔ Off Hand for dual-wield types) are atomic and re-checked.
- Preview items (origin `Dev`) can never enter an inventory or be equipped.

### 12.3 Requirements policy

- Checked on the server against the character level and **total** attributes (allocated + bonuses from other active items).
- **No circular dependencies:** the active set is the *least fixed point* (`Requirements.activeSet`): start with nothing active, repeatedly activate every item whose requirements are met by allocated points + the bonuses of already active items, until nothing changes. An item never counts its own attribute bonus toward its own requirement.
- The **resulting** equipment configuration is evaluated. An equip / unequip / swap that would make another currently active item inactive is **rejected** ("X would no longer meet its requirements"). Inactive items can always be unequipped.
- Items can become inactive without an equipment change (e.g. future attribute resets). Inactive items grant **no stats**, are **never destroyed or moved**, show red requirements and an "Inactive" line in the tooltip.

### 12.4 Sorting

Server-side, deterministic: category (`SortCategoryOrder`) → rarity (Unique, Rare, Magic, Normal) → item level (high first) → base name (A–Z) → instance id (stable tie-breaker). Items are packed from slot 1; empty slots end up last. Equipment is never touched. Search and the category filter only dim non-matching items – they never move anything.

### 12.5 Tooltips, advanced info and comparison

- **Tooltip:** name (rarity colour), base, rarity / unique tier / type, quality, weapon or defence properties, item level, requirements (unmet ones in **red**), implicits, unique modifiers, prefixes and suffixes, flavour, dividers. Kept inside the screen.
- **Alt (advanced):** per modifier – Prefix / Suffix / Implicit / Unique, tier T5–T1, rolled value, min–max range, Local / Global scope, hybrid flag, modifier group, tags and status (*active*, *display only*, *RESERVED – no effect yet*, *local*). Reserved modifiers are greyed and marked ◇.
- **Shift (compare, inventory items):** side-by-side panels with the equipped item(s) and green (+) / red (−) stat differences. Rings: one panel per ring slot. Two-handers: compared against Main Hand **plus** the off-hand item they would displace. Weapon DPS is compared as weapon DPS and never turned into spell damage. Shift + Alt together show comparison with advanced info.

### 12.6 Save format (session only)

Character save schema **v3** (`SaveSchema.CURRENT_VERSION = 3`): `inventory = { capacity, items = { { slot, item } } }`, `equipment = { items = { { slot, item } } }`, `quarantine = { { reason, data } }` with items in `ItemSerialize` format. Migration v2 → v3 converts the old inventory array / equipment map and adds an empty quarantine. **Load policy** (`InventorySave.load`): every item is deserialized and validated (never rerolled); invalid, `Dev`-origin and duplicate instances (equipment first) go to **quarantine** with a reason (max 50 entries); items in an incompatible equipment slot or an invalid loadout move to the inventory; out-of-range slots move to the first empty slot; overflow goes to quarantine. The data is written to the in-memory character after every change. **There is no DataStore: items are lost when the player leaves the server.**

### 12.7 Stat integration

`EquipmentStats.collect` sums the **global** modifiers of **active** equipped items once per change (event-driven: equip, unequip, level-up, attribute allocation, respawn) and recomputes from scratch, so repeated equip/unequip can never accumulate. Local modifiers stay on the item (weapon damage, local attack speed / crit, armour / evasion / block). Attribute modifiers become **bonus attributes** (shown separately from allocated points; *+all attributes* adds to Strength, Dexterity, Intelligence and Vitality) and feed the normal attribute conversions. Functional subset (exact formulas in BALANCE.md):

| Status | Stats |
|---|---|
| **Active** | maximum life, maximum mana, life regeneration, mana regeneration, Strength / Dexterity / Intelligence / all attributes, increased spell damage, increased Holy damage, increased critical strike chance, critical strike multiplier, cast speed (cast time only, **never cooldowns**), movement speed |
| **Display** | Fire / Cold / Lightning / Holy / Chaos resistance, all elemental resistance (Fire, Cold, Lightning only), maximum resistances – capped at 75 % (hard max 90 %), shown in the character panel, **no damage mitigation yet** |
| **Reserved** | everything else (attack speed, added attack damage, life on hit, accuracy, armour/evasion as global stats, …) – listed as "Reserved (no effect yet)" |

Resources: life and mana keep their **absolute** values and are clamped to new maxima – equipping never refills or heals; level-ups still refill. Death never removes items. Flame of Judgment and Holy Bolt keep their behaviour; they only gain the generic spell / Holy / crit / cast-speed modifiers.

### 12.8 Studio developer tools

F4 → *Items & Equipment* → *Inventory & Equipment* (Studio-only `InventoryDev` RemoteFunction): Add Preview to Inventory (copy of the inspected item with a **new id**), Generate + Grant, Grant Starter / Caster / High-Level set (`DevLoadouts`, midpoint rolls), Fill Inventory, Unequip All, Clear Inventory, Clear Equipment, Print Inventory, Print Equipment, Validate Ownership, Print Stat Contributions, Save Round Trip. Granted items have origin **`DevGrant`**: equippable for testing, never part of a future economy. Every grant gets a fresh server id.

### 12.9 Known limitations (P2.2)

- Not tested in Studio; layout sizes and colours are first-pass.
- Session-only items (no DataStore). No drops yet – items come only from the Studio tools.
- Placeholder icons (category glyphs from `Config/Inventory.CategoryIcons`; a base's `visual.icon` replaces them once real assets exist).
- One request in flight at a time; the client shows changes only after the server confirms (no optimistic prediction).
- Resistances have no mitigation; reserved modifiers have no effect; weapon damage is not used by the Archangel's spells.
- PC mouse/keyboard only (no gamepad or touch inventory).
