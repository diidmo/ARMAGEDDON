# ARMAGEDDON – Itemization and Rune Design

> **Status: design documentation only (written in M9, 2026-12-06).** Nothing in this document is implemented. It describes the planned Phase 2+ systems so that Phase 1 code (especially `SkillResolver`) keeps the right shape. Every number, modifier, drop weight and socket unlock below is **[Preliminary]** and will be tuned during implementation. Tags follow `GAME_DESIGN.md`: **[Approved]**, **[Preliminary]**, **[Open]**.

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
- Affixes have their own modifier tiers (separate from the T5–T0 unique/rune scale; naming [Open], to avoid confusion it may use "affix tier 1–N").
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
- No rune, socket, unique or item code exists yet. Do not implement before Phase 2 approval.

## 8. Open questions [Open]

- Final rune list per class; class-restricted runes?
- Socket counts per skill and unlock sources; rune removal cost.
- Rune acquisition (drops only, crafting, vendor recipes?), rune levels/quality.
- Stacking rules (same family on several skills is fine; same family twice on one skill?).
- Whether the item rarity "Divine" (GAME_DESIGN §12) stays as a separate rarity, merges into T0 uniques, or is renamed to avoid confusion with T0 Divine Runes.
- Affix tier naming so it does not clash with T5–T0.
- Trade and SSF rules for T0 items.

## 9. Wings – Celestial Ascension (separate system) [Approved 2026-12-06]

Wings are **not** part of ordinary itemization. Full design: [WING_PROGRESSION_DESIGN.md](WING_PROGRESSION_DESIGN.md). This decision supersedes every earlier proposal involving randomly dropped wing equipment, wing affixes, tradable wings and enchantment transfers.

- Every character has a permanent pair of wings in its own equipment-panel slot; wings are not inventory items.
- Wings never drop, cannot be traded, sold, discarded, destroyed or replaced by random equipment, and have no random affixes. They are excluded from item generation, inventory, crafting, unique drop pools and the drop weights in §6.
- Progression: tiers T5 Awakened → T4 Guardian → T3 Seraphic → T2 Exalted → T1 Celestial → T0 **Divine Wings**, each +0 to +9, upgraded with gold and account-bound materials. Stats come only from tier and enchantment level.
- The T5–T0 scale mirrors uniques and runes; as with runes, only **T0** is called **Divine**.
- The unique/rune hierarchy in §2–§6 is unchanged.
