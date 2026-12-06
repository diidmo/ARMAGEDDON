# ARMAGEDDON – Game Design Document

**Version:** 0.2 (GDD) + Phase 1 approvals
**Status legend:** **[Approved]** = agreed requirement. **[Preliminary]** = proposal or placeholder, must be tested/approved before it is final. **[Open]** = undecided, do not finalize without approval.

Technical requirements live in [TECHNICAL_DESIGN.md](TECHNICAL_DESIGN.md), the roadmap in [ROADMAP.md](ROADMAP.md), numbers in [BALANCE.md](BALANCE.md).

---

## 1. Project Vision [Approved]

| | |
|---|---|
| Working title | ARMAGEDDON |
| Platform | Roblox |
| Genre | Hack-and-Slash Action RPG |
| Inspirations | Hero Siege, Path of Exile, Diablo |
| Theme | Angels versus demons during Armageddon |
| Language | English |

ARMAGEDDON is a progression-focused action RPG in which players take the role of celestial warriors fighting against demonic armies. It combines accessible combat with deep character progression, randomized equipment, build diversity, crafting, and an infinitely scaling endgame.

The campaign serves as an introduction. The primary gameplay experience begins after completing Act IV and unlocking The Abyss.

### Core design pillars

- Satisfying combat against large groups of enemies.
- Extremely rewarding loot and character progression.
- Multiple viable builds within every class.
- Powerful build-defining unique items.
- Rare and exciting item drops.
- Infinite endgame progression.
- Fast campaign progression.
- Long-term character optimization.
- Solo and multiplayer accessibility.
- No direct pay-to-win monetization.
- High-quality animations, sound effects, visual effects and UI.

Players should experience a significant difference between an early-game character and a fully developed endgame character. Powerful builds should eventually be capable of clearing entire groups of enemies with a single attack or chain reaction.

> Objective: not simply a functional Roblox game, but an ARPG that players genuinely enjoy grinding for hundreds of hours.

---

## 2. Core Gameplay Settings [Approved]

| Feature | Design |
|---|---|
| Camera | Fixed isometric perspective |
| Movement | WASD |
| Combat | Manual attacks and abilities |
| Aiming | Mouse cursor |
| Maximum character level | 255 |
| Campaign | Four acts |
| Campaign level range | 1–60 |
| Endgame level range | 60–255 |
| Endgame system | Infinitely scaling Abyss |
| Launch classes | Four |
| World structure | Shared town and private combat instances |
| Attribute allocation | Manual |
| Death penalty | Experience loss |
| Game modes | Trade and Solo Self-Found |
| Prestige/Rebirth | None |
| Monetization | Cosmetics and non-pay-to-win quality of life |

Reaching level 255 does not end character progression. Players continue improving equipment, optimizing builds and progressing deeper into The Abyss.

---

## 3. World and Lore [Approved]

Armageddon has begun. The gates of Heaven have fallen, and demonic armies have invaded the mortal realm. The player belongs to one of the celestial orders tasked with stopping the invasion.

During the campaign, players discover that the invasion originates from a seemingly bottomless demonic abyss. After defeating the final campaign boss, players gain access to The Abyss and begin an endless descent into increasingly dangerous territory.

### Main locations

**The Celestial Sanctuary** – shared multiplayer town and safe zone (combat disabled) containing: vendors, personal inventory and stash access, crafting stations, trading systems, party management, character management, campaign portals, Abyss access.

**The Mortal Realm** – primary campaign setting. A world devastated by demonic corruption, ruined cities, fallen sanctuaries and ongoing warfare.

**The Abyss** – primary endgame environment. An infinitely expanding network of demonic territories, encounters, bosses and treasure locations. Mechanically inspired by Path of Exile's Delve system, but must have its own identity, assets, encounters and mechanics.

---

## 4. Character Classes

Four launch classes. Names are **[Preliminary]** working names, except **Archangel**, which is the intended mage class name. All archetypes remain flexible: players can combine abilities and passives from different branches within their class.

### Archangel – Mage
- Primary attribute: Intelligence. Weapons: Staff, Wand, Sceptre.
- Archetypes: Holy Fire, Divine Lightning, Celestial Frost.
- Example abilities: Flame of Judgment (beam of divine light striking random nearby enemies, with splash – revised M5), Divine Chain (lightning chaining between enemies), Celestial Orb (persistent orb damaging nearby enemies), Meteor of Heaven (large celestial meteor), Frost Nova (freezing AoE explosion), Absolute Zero (powerful cold ability).
- Identity: high spell damage, large explosions, elemental effects, excellent screen-clearing potential.

### Seraphim – Warrior
- Primary attribute: Strength. Weapons: one-handed swords, two-handed swords, axes, maces, shields.
- Archetypes: Juggernaut, Berserker, Templar.
- Example abilities: Divine Slam, Heavenly Whirlwind, Holy Cleave, Wrath of Heaven, Celestial Charge, Divine Protection.
- Identity: high survivability, heavy impacts, melee area damage, powerful weapon-based scaling.

### Virtue – Ranger
- Primary attribute: Dexterity. Weapons: Bow, Crossbow.
- Archetypes: Sharpshooter, Storm Archer, Demon Hunter.
- Example abilities: Piercing Arrow, Arrow Barrage, Rain of Judgment, Celestial Arrow, Multishot, Storm Shot.
- Identity: high mobility, attack speed, critical strikes, projectile-based screen clearing.

### Dominion – Summoner
- Primary attribute: Intelligence. Weapons: Staff, Wand, Sceptre, Grimoire.
- Archetypes: Spirit Army, Celestial Guardians, Soul Reaper.
- Example abilities: Summon Fallen Warrior, Summon Divine Guardian, Soul Explosion, Army of Heaven, Spirit Curse, Celestial Empowerment.
- Identity: persistent minions, summoned armies, curses, supportive abilities, indirect damage.

---

## 5. Character Progression

### Character levels [Approved]
Maximum level 255. The campaign should be short, enjoyable and progression-focused. Players naturally reach ~level 60 when completing Act IV without stopping to grind.

| Campaign | Level range | Target duration |
|---|---|---|
| Act I | 1–15 | 15–20 min |
| Act II | 15–30 | 20–25 min |
| Act III | 30–45 | 25–30 min |
| Act IV | 45–60 | 30–45 min |

Total campaign target: ~90–120 minutes. The campaign must not become a long barrier to endgame.

### Endgame progression targets [Preliminary]
For an average efficient player. Not hard requirements; strong builds may progress much faster.

| Level | Approx. total playtime |
|---|---|
| 60 | 2 h |
| 80 | 4 h |
| 100 | 8 h |
| 125 | 15 h |
| 150 | 25 h |
| 175 | 45 h |
| 200 | 75 h |
| 225 | 125 h |
| 250 | 200 h |
| 255 | 225 h |

### Experience system
- **[Approved]** XP from: normal enemies, elite enemies, bosses, completing encounters, completing campaign objectives.
- **[Approved]** Enemy XP scales with monster level and difficulty.
- **[Approved]** An XP penalty discourages farming enemies far below the player's level.
- **[Open]** Exact XP formula. Do not finalize before testing real kill rates and encounter times. The curve must be configurable in a dedicated balancing module.
- **[Preliminary – M6 prototype, owner-specified]** XP to next level `floor(100 × level^1.65)`; normal monster XP `floor(25 × monsterLevel^1.3)`; no penalty up to 10 levels below the player, then −5 percentage points per level (min 1%, min 1 XP per eligible kill); no bonus for higher-level monsters. Lives in `Config/Experience` (see BALANCE.md). Not the final campaign/endgame curve.
- **[Preliminary – M6 prototype rule]** Arena monster level = wave number. XP goes to the player with the killing blow (temporary until party rules exist, §15). Training dummies and Studio stress-test enemies give no XP.

---

## 6. Attributes and Character Statistics

**[Approved]** Every level gained grants three attribute points, one skill point, and a small automatic increase in base health and mana. At max level: 762 earned attribute points and 254 earned skill points. Points are manually allocated. Every class can invest in every attribute. Players must be able to reset points via an accessible in-game system or currency.

| Attribute | Primary purpose |
|---|---|
| Strength | Physical attack damage |
| Dexterity | Attack speed and accuracy |
| Intelligence | Spell damage and maximum mana |
| Vitality | Maximum life and life regeneration |

**Secondary offensive stats:** physical damage, elemental damage, holy damage, shadow damage, attack speed, cast speed, critical strike chance, critical strike damage, accuracy, penetration, area of effect, projectile count, projectile speed, chain count, minion damage, minion attack speed.

**Secondary defensive stats:** maximum life, armor, evasion, energy shield, elemental resistances, holy resistance, shadow resistance, life regeneration, life leech, block chance, damage reduction.

**Utility stats:** movement speed, cooldown reduction, mana regeneration, maximum mana, resource cost reduction, skill duration.

**Farming stats:** item rarity, item quantity, gold find, experience gain.

**[Open]** Exact conversion values, caps and stacking rules must be defined before the final combat system. Avoid stats that do not provide meaningful build choices.

**[Preliminary – M6 prototype values, owner-specified]** Strength +0.5% increased physical attack damage; Dexterity +0.15% increased attack speed (attacks only); Intelligence +0.5% increased spell damage and +1 maximum mana; Vitality +3 maximum life and +0.02 life regeneration per second. Per level: +2 maximum life, +1 maximum mana. Start: 100 life, 100 mana, 1 life/s, 5 mana/s. Increased modifiers add together before multiplying. Equipment attributes will be tracked separately from allocated points. Character panel (C) shows these values; attribute reset is a Studio dev tool for now (the player-facing reset system is **[Open]**).

---

## 7. Skills and Skill Trees [Preliminary structure]

Each class has its own skill tree with active abilities, passive bonuses and ability-specific upgrades. One skill point per level.

The skill system should support: unlocking active abilities, increasing ability levels, damage, cooldown reduction, area of effect, projectile count, chains, explosions, improved elemental effects, improved minions, changed ability behavior. Upgrades must provide meaningful mechanical changes, not only numbers.

**Example – Divine Chain:** a basic lightning ability that initially damages a few enemies. Through skills, equipment and uniques it may gain additional chains, increased lightning damage, cast speed, shock effectiveness and enemy death explosions. A fully developed build should potentially clear entire groups through chain reactions.

**Requirements [Approved]:** multiple viable builds per class; no mandatory single build; skills stay relevant in endgame; meaningful choices; total skill points must not allow maximizing every meaningful upgrade; respec available; skill definitions data-driven and reusable.

**[Open]** Skill level cap, tree layout, point costs.

### Runes – planned skill support system [Preliminary concept, NOT implemented]

Inspired by Path of Exile's support gems. Skills will be modified by **skill levels, class skill trees, passive bonuses, equipment affixes, unique item effects and Runes** (support runes socketed directly into a skill). **Terminology [Approved 2026-12-06]:** runes come in six tiers – T5 Lesser Rune, T4 Empowered Rune, T3 Greater Rune, T2 Exalted Rune, T1 Celestial Rune, T0 Divine Rune. **Only T0 runes are called Divine Runes**; "Divine Rune" no longer means runes in general. Full design: [ITEMIZATION_DESIGN.md](ITEMIZATION_DESIGN.md). None of these systems exist yet; only the architecture is prepared (M5).

- **Architecture rule [Approved M5]:** base skill definitions stay separate from *resolved* runtime parameters. Every source of modification produces modifiers; one server-side resolution layer (`SkillResolver`) combines them. Skills are never rewritten per modifier.
- **Modifier kinds the resolver must eventually support:** increased damage, more damage, additional targets, increased area of effect, splash damage modifiers, cooldown recovery rate, mana cost modifiers, additional projectiles, pierce, chain, critical strike modifiers, and behaviour modifiers. M5 implements only additional targets, area of effect, splash points/increased splash and the existing increased/more damage hook.
- **Formulas [Preliminary]:** target count = base + additional; **increased area of effect scales the area**, so radius = base radius × √(1 + increased AoE) (100% increased AoE → radius ×1.414, area ×2); targeting range is separate and not changed by AoE; splash % = (base % + added percentage points) × (1 + increased splash).
- **Example future runes (design examples only):** additional targets, increased AoE, more damage, increased cooldown recovery, increased splash damage, reduced mana cost, additional strikes, on-kill triggered beams.
- **Tiers [Approved structure, values Preliminary]:** T5 Lesser → T4 Empowered → T3 Greater → T2 Exalted → T1 Celestial → T0 Divine. Higher tiers are rarer and stronger; T0 Divine Runes are exceptionally rare, powerful and build-defining.
- **Socketing [Approved]:** runes socket **directly into skills** (not into equipment). Socket unlocks are [Preliminary] (see ITEMIZATION_DESIGN.md).
- **[Open]:** exact socket counts and unlock levels, rune acquisition, rune levels/quality, stacking rules, which skills accept which runes, all modifier values and drop weights.
- **Not implemented:** no Phase 2 rune, item or socket system exists in code (documentation only, M9).

---

## 8. Combat System

Combat must feel responsive, satisfying and powerful. Large enemy groups and visually rewarding attacks are central.

### PC controls

| Input | Action | Status |
|---|---|---|
| WASD | Movement | Approved |
| Left mouse button | Primary attack (Phase 1: **Holy Bolt**, hold to cast continuously) | Approved |
| Right mouse button | Secondary attack or skill (Phase 1: **Flame of Judgment**) | Approved |
| Q / E / R / F | Active skills | Preliminary |
| Space | Dodge / dash | Approved |
| 1–4 | Potions | Preliminary |
| I | Inventory and equipment (P2.2: implemented; drag-and-drop, right-click equip/unequip, Shift compare, Alt details) | Approved (P2.2 specification) |
| K | Skill tree | Preliminary |
| C | Character statistics | Preliminary |
| M | World or Abyss map | Preliminary |

Players move with WASD and aim toward the mouse cursor. Movement and aiming are independent. Players can move while attacking when appropriate for the ability. **No automatic attacks:** nothing activates without player input. Aimed skills use the mouse; a skill may *select* its own targets once the player activates it (approved exception, M5: Flame of Judgment picks random nearby enemies).

### Combat requirements [Approved]
Responsive input; reliable hit detection; server-authoritative damage; attack and cast speed scaling; critical strikes; cooldowns; mana consumption; status effects; AoE, projectile, melee and minion combat; damage numbers; enemy health bars; clear enemy attack telegraphs; dodge/dash; satisfying impact effects; visually distinct abilities.

### Damage types [Approved in the P2.1 specification]
**Physical, Fire, Cold, Lightning, Holy, Chaos** (Fire, Cold and Lightning are elemental; "Shadow" is replaced by Chaos). **Poison is an ailment** (from Physical or Chaos damage), not a damage type.

### Defences [Approved in the P2.1 specification]
Armour, evasion, block, spell suppression and resistances (Fire, Cold, Lightning, Holy, Chaos). **No Energy Shield. No Physical Resistance.** Resistance cap **75 %** [Preliminary hard maximum 90 % with +maximum resistance].

**[Open]** Final damage formula, armour/evasion mitigation formulas, critical strike formula, ailment effects. P2.1 defines these stats on items only; they have no combat effect yet (ITEMIZATION_DESIGN §10.5). **P2.2:** resistances from equipment are aggregated, capped at 75 % and shown in the character panel, but do **not** reduce damage yet (owner choice: display only).

Combat must support extreme build scaling without uncontrolled exponential damage growth or infinite proc loops.

---

## 9. Campaign [Approved outline]

Four acts, each with three regular combat zones and one boss zone (16 zones). Focus on combat, loot and progression – not lengthy dialogue, fetch quests or excessive travel.

| Act | Levels | Setting | Purpose | Boss |
|---|---|---|---|---|
| I – The Fallen Gates | 1–15 | Destroyed celestial gates, fallen sanctuaries, ruined heavenly fortifications, initial invasion | Introduce movement, attacks/skills, equipment, attribute allocation | The Gatebreaker |
| II – The Corrupted Lands | 15–30 | Corrupted forests, ruined villages, infestations, fallen kingdoms | Elite enemies, more dangerous attacks, expanded build customization | The Lord of Corruption |
| III – The Infernal War | 30–45 | Burning battlefields, demonic fortresses, celestial vs infernal war | Larger groups, complex encounters, stronger boss mechanics | The Infernal Commander |
| IV – Armageddon | 45–60 | Demonic citadels, volcanic environments, apocalyptic landscapes, portals to the infernal realm | – | The Herald of Apocalypse |

Defeating the final boss unlocks The Abyss.

---

## 10. The Abyss – Infinite Endgame

Primary long-term system, inspired by the structure of Path of Exile's Delve.

### Core mechanics [Approved]
Infinitely expanding procedural node map; multiple connected paths; increasing depth and monster difficulty; different encounter types; randomized rewards; special treasure nodes; rare boss encounters; persistent completed-node progression.

Players select a connected node and enter a private combat instance. Completing it unlocks connected nodes. Failing returns the player to a safe zone; the failed node must be attempted again from the beginning. Completed nodes remain unlocked.

### Encounter types [Preliminary list]
- **Demonic Horde** – large groups of ordinary enemies.
- **Infernal Siege** – waves of progressively stronger enemies.
- **Elite Ambush** – groups of powerful elites.
- **Corrupted Treasury** – extra equipment and currency.
- **Soul Harvest** – extra crafting materials.
- **Demon Overlord** – powerful boss.
- **Abyssal Citadel** – rare, challenging, potentially exclusive uniques.

New encounter types must be easy to add through configuration modules.

### Depth and monster level [Preliminary]
- Depth 1 = monster level 60; +1 monster level per depth; cap 255 at depth 196; depth continues indefinitely.
- Beyond monster level 255, difficulty grows via monster health, damage, elite modifiers, encounter modifiers, boss difficulty, enemy composition.
- Example formulas: health multiplier `1.015 ^ (Depth - 1)`, damage multiplier `1.008 ^ (Depth - 1)`. Experimental.
- Do not apply the same scaling twice (monster level and depth). Infinite scaling must stay numerically stable (no overflow/performance issues).

### Rewards
Deeper levels improve access to rare equipment, high-tier modifiers, uniques, crafting materials, rare currencies, exclusive boss rewards, special encounters. Rewards stay desirable after level 255. Max item level provisionally 255. **[Open]** Abyss access costs and special entry requirements.

---

## 11. Death Penalty

**[Approved]** Death causes XP loss, calculated from the XP required for the next level. Players cannot lose levels. Equipped items are never lost.

| Area | XP loss [Preliminary values] |
|---|---|
| Act I | 0% |
| Act II | 0% |
| Act III | 3% |
| Act IV | 5% |
| The Abyss | 10% |

**Death in The Abyss [Approved]:** the encounter fails → XP loss → respawn in safe zone → node must be retried → the encounter resets completely → completed nodes stay unlocked.

**[Open]** Collected loot on failed encounters; multiplayer death rules.

---

## 12. Loot and Equipment

Loot is one of the most important systems. Players must constantly have opportunities to improve; rare drops must feel exciting.

### Rarities [Preliminary]

| Rarity | Design |
|---|---|
| Normal | No randomized affixes (implicits only) |
| Magic | 1–2 randomized affixes (max 1 prefix + 1 suffix) |
| Rare | 3 or more randomized affixes, up to the category's prefix/suffix capacity (max 8 on body armour and two-handers) |
| Unique | Handcrafted, build-defining modifiers; tier T5–T0 |
| Divine | **[Open] – not implemented.** P2.1 implements only Normal, Magic, Rare and Unique; whether "Divine" stays a rarity is still open (ITEMIZATION_DESIGN §8) |

Corrupted is an item **state**, not necessarily a rarity. Normal, rare and unique items may become corrupted via future crafting.

### Slots [Approved in the P2.1 specification]
Ten equipment slots: Helmet, Body Armour, Gloves, Boots, Main Hand, Off Hand (weapon, shield, focus or quiver), Amulet, Ring 1, Ring 2, Belt. The equipment panel has an eleventh, separate **Wings panel slot**.

**P2.2 (implemented):** 60-slot inventory (one item per slot, no stacking) and equipping into the ten slots with atomic, server-authoritative transactions, requirement checks (level and attributes, no circular dependencies) and two-hand / off-hand / dual-wield rules (no dual-wield bonuses). Equipped items feed a functional subset of stats (life, mana, regeneration, attributes, spell / Holy damage, critical strikes, cast speed, movement speed); other modifiers are reserved. Details: ITEMIZATION_DESIGN §12.

**Wings** have their own permanent equipment-panel slot but are **not** an item slot: random equipment can never occupy or replace it (see *Wings – Celestial Ascension* below).

### Item design
Support base types, item levels (1–255), required levels, attribute requirements, randomized modifiers, modifier tiers, implicit/explicit/unique modifiers, quality (0–20 %), corruption (not implemented). **Prefix/suffix system implemented in P2.1** with per-category capacities, modifier groups and tags, and ordinary affix tiers **T5–T1** (T0 reserved for uniques/runes). Details: ITEMIZATION_DESIGN §10.

Rare items may outperform uniques numerically; uniques stay valuable through special mechanics. A well-rolled rare should remain exciting in late endgame. Progression must not depend exclusively on higher rarity.

### Item and rune tiers T5–T0 [Approved structure 2026-12-06; all values Preliminary]

Uniques and runes share one tier scale, from common to legendary: **T5, T4, T3, T2, T1, T0**.
- **T5 uniques** give useful mechanics (build-enabling, levelling-friendly) but never trivialise endgame content.
- **T0 uniques** and **T0 Divine Runes** are exceptionally rare, powerful and build-defining – chase items, not requirements.
- **Perfectly crafted rares stay competitive** with uniques in raw stats; uniques compete through mechanics, not by obsoleting rares.
- Modifiers, drop weights, socket unlocks and all values are **[Preliminary]**. Full design: [ITEMIZATION_DESIGN.md](ITEMIZATION_DESIGN.md). The item foundation (bases, affixes, generation, local calculation) exists since P2.1; drops, inventory, runes and unique mechanics do not.

**Example uniques (illustrative numbers):**
- *Armageddon's Edge* (Two-Handed Sword): 320–480 physical damage; 35% increased attack speed; 120% increased physical damage; enemies you kill explode for 10% of their max life as Holy damage.
- *Heaven's Wrath* (Celestial Staff): 180–360 lightning damage; 30% increased cast speed; +3 to lightning skills; lightning skills chain five additional times.

### Wings – Celestial Ascension [Approved 2026-12-06; all values Preliminary]

Supersedes every earlier proposal of randomly dropped wing equipment, wing affixes, tradable wings and enchantment transfers. Full design: [WING_PROGRESSION_DESIGN.md](WING_PROGRESSION_DESIGN.md).
- Every character starts with a **permanent pair of basic angel wings**, shown in a dedicated equipment-panel slot. Wings are a character progression system, **not inventory items**.
- Wings never drop from monsters and cannot be traded, sold, discarded, destroyed or replaced by random equipment. No random affixes.
- **Tiers:** T5 Awakened, T4 Guardian, T3 Seraphic, T2 Exalted, T1 Celestial, T0 **Divine Wings**; each with enchantment levels **+0 to +9**. T0 Divine Wings +9 is the maximum.
- **Enchanting** costs gold and dedicated **account-bound** materials, uses RNG and gets progressively harder; early upgrades are accessible to new players, the top requires substantial endgame investment. Failures may consume gold and materials but **never destroy the wings**. Downgrades, success rates, protection and costs are [Open].
- **Ascension:** +9 unlocks ascension to the next tier with additional resource and progression requirements; success is permanent. **No regression:** next tier +0 ≥ previous tier +9 in core stats.
- **Materials:** account-bound, earned only through gameplay (normal and elite monsters, bosses, Deep Abyss, advanced endgame challenges); top-tier materials genuinely rare. Never sold for Robux.
- **Stats** come only from tier and enchantment level; room for future chosen specializations (never random affixes).
- **Visuals:** distinct look per tier; enchanting milestones add glow and animated energy; imported meshes, textures, rigs and animations supported. Cosmetic wing skins may come later and never add power.

### Loot requirements [Approved]
Rarity colors; clear ground labels; distinct rare-drop sounds; exciting VFX for valuable drops; detailed tooltips; item comparison; configurable drop tables; future customizable loot filter; server-generated item IDs; secure ownership and persistence.

---

## 13. Enemies and Bosses

- **Normal enemies:** basic melee, ranged, fast, spellcasting, large/slow, summoners. Used for satisfying large-scale combat.
- **Elite enemies:** stronger versions with modifiers (movement/attack speed, health, elemental damage, projectiles, regeneration, defenses, extra abilities). Better XP and loot.
- **Bosses:** unique attacks, telegraphs, phases where appropriate, positioning requirements, valuable rewards, rare boss-specific uniques. Challenging without relying only on huge health pools.

Enemy stats and behavior must be configurable and reusable.

---

## 14. Crafting and Economy [Open]

Possible crafting: add/remove/reroll modifiers, upgrade rarity, improve quality, sockets (if implemented), corrupt, improve modifier tiers, specialized equipment. Materials primarily from gameplay.

Possible economy: gold, multiple crafting currencies, vendors, player trading, stash, material storage.

Do not build a complicated crafting system before item generation works.

---

## 15. Multiplayer and Game Modes

Shared Sanctuary; combat in private instances; parties for campaign and Abyss (eventually).

- **Trade mode:** exchange equipment and eligible currencies; player economy.
- **Solo Self-Found:** no equipment/currency from other players; must remain viable. Trade and SSF economies, stashes and characters are separated.

**[Open]** Mode migration, SSF party rules, multiplayer loot rules, enemy health/damage scaling, XP and loot distribution, party ownership, disconnects, encounter completion, boss rewards, death and respawn rules. Do not finalize without approval.

---

## 16. Inventory and User Interface

Polished dark-fantasy interface: celestial gold, dark backgrounds, demonic red accents. Should feel like a dedicated ARPG, not a generic simulator.

Required interfaces: character selection, class selection, main HUD, health and mana, XP bar, skill hotbar, skill tree, character stats, attribute allocation, inventory, equipment panel, tooltips, vendors, stash, crafting, trading, party, campaign progression, Abyss node map, settings.

Abyss map shows: current depth, connected/completed/available/locked nodes, bosses, special reward encounters, monster levels, rewards.

UI must stay readable during intense combat. Avoid clutter, unnecessary popups and intrusive notifications. **[Open]** inventory layout.

---

## 17. Visual and Audio Direction [Approved]

Stylized dark fantasy.
- **Celestial:** gold, ivory, white marble, divine symbols, luminous architecture, holy energy, wings and halos.
- **Demonic:** dark stone, crimson, blackened metal, lava, corrupted crystals, infernal architecture, demonic energy.

Effects impressive but readable. Enemy attack indicators must stay visible even during powerful player abilities.

Audio: impacts, crits, spells, rare loot, unique drops, boss music, ambience, distinct ability audio.

All assets must be original, appropriately licensed or otherwise authorized.

### Infernal art direction [Approved 2026-12-05, from the owner's M4 reference images]

The owner supplied five reference images to define the *mood* of demonic areas. They are references for direction only; ARMAGEDDON's models and environments must be original and must not copy them.

- **Style:** stylized low-poly dark fantasy. Simple, bold shapes and flat-ish materials; detail comes from lighting and silhouette, not textures.
- **Environment:** dark stone floors and walls, crimson and black palette, glowing infernal crystals (red/orange neon), lava cracks and lava channels, demonic portals (horned stone arches with a glowing surface), atmospheric red fog and bloom.
- **Demons:** crimson skin, black horns and claws, glowing yellow-orange eyes, hunched aggressive posture, clear and *distinct silhouettes* per enemy type so players can read a horde at a glance.
- **Readability first:** enemy telegraphs (red ground circles) must remain visible on the dark floor and through player effects; decoration never blocks movement or projectiles unexpectedly.
- **Performance:** enemy models must stay lightweight (few parts, no Humanoids, no per-model scripts) so hundreds can be on screen; one model per enemy type, built in one replaceable function.
- **Phase 1 (M4):** placeholder geometry built from Parts in code (`ArenaService`, `EnemyController.buildModel`).
- **M9 polish:** animated lava (pulse, flowing streams, bubbles, small eruptions), portal swirl, pulsing crystals and cracks, embers and ash, mixed stone materials, wall spikes and runes. Infernal crystals are now **magenta-crimson** so that pure red stays reserved for enemy attack telegraphs. Boss summons emerge from lava vortices in a ring around the boss. Effects stay lightweight (pooled, client-only) with Low/Medium/High cosmetic quality presets that never hide warnings. Audio architecture exists (categories, settings, hooks); real audio assets are still to be chosen (only original or properly licensed assets).

---

## 18. Monetization [Approved principles]

Cosmetics and non-pay-to-win quality of life: cosmetic wing skins (appearance only – wing progression, materials and upgrade success are never sold), halos, armor appearances, weapon skins, alternative spell effects, auras, portal effects, titles, cosmetic pets.

Never sell: wing upgrade materials, guaranteed upgrade success or any wing progression, damage upgrades, exclusive powerful equipment, attribute points, skill points, exclusive combat abilities. Must comply with Roblox policies. Not a priority in early development. **[Open]** final products.

---

## 19. Phase 1 Prototype Requirements [Approved 2026-12-05]

Scope of the first vertical slice (see ROADMAP.md for milestones):

- Playable **Archangel**; small demonic combat arena.
- **Camera:** isometric; pitch, yaw, distance, FOV, zoom limits and smoothing configurable.
- **Movement:** WASD; mouse-based aiming independent of movement.
- **Holy Bolt** (LMB): projectile. Holding LMB casts continuously according to cast speed, cooldowns and available mana.
- **Flame of Judgment** (RMB) **[Approved, revised at M5]:** manually activated, automatically targeted. Calls down a beam of divine light on a *uniformly random* living enemy within range (no nearest/health/elite/cursor priority); the primary target takes full damage, enemies around it take a percentage as splash damage (inherits damage type and crit). Base: 45–65 Holy, 1 target, 60-stud targeting range, 30% splash in 8 studs, 20 mana, 2 s cooldown, 0.25 s impact delay, 5% crit ×1.5. No eligible enemy → the cast does nothing and costs nothing. Holding RMB recasts whenever possible. Replaces the earlier ground-targeted AoE design.
- Combat is manual: abilities only activate on player input. Holy Bolt is aimed with the mouse; Flame of Judgment selects its own random targets after activation.
- **Dodge/dash** (Space): configurable distance and cooldown; server-validated movement; responsive client presentation; **no invulnerability frames by default**. **[Preliminary – M7 values]** 15 studs, 0.15 s, 2 s cooldown, 0 mana, 1 charge; direction = WASD (screen-relative) or facing, never the mouse; passes through enemies, not walls. Future modifiers (distance, recovery, charges, duration) are planned hooks.
- **Enemies:** Lesser Demon (melee) first; **Infernal Imp** (ranged) required before Phase 1 is complete. **[Preliminary – M7 values]** Imp: 25 HP, 8–12 Fire, speed 8, keeps ~25 studs, 0.6 s telegraphed wind-up every 2.5 s, 35 studs/s dodgeable fireballs, no homing, no friendly fire; ~20% of each wave from wave 3.
- **Boss:** *The Gatekeeper* – simple prototype boss with telegraphed melee and AoE attacks and a boss health bar. **[Preliminary – M8 values]** "Guardian of the Infernal Gate", level 10, 2,000 HP, ×10 XP, appears after wave 10; Infernal Slam (circle), Crescent Cleave (120° cone), Infernal Nova (16 projectiles); three phases (70% / 30%) with Summon Legion on entering II and III; phase III attacks and moves faster; no enrage timer, no damage caps or invulnerability phases; no loot yet.
- Health, mana, XP gain, leveling, basic HUD, responsive combat.
- **Visual direction:** simple placeholder geometry establishing the identity – dark stone, crimson lighting, infernal crystals, demonic portals. Combat readability over detail.
- **Data:** in-memory player data with a versioned save schema; **no DataStore saving in Phase 1**.

---

## 20. Outstanding Design Decisions [Open]

Do not finalize independently:

- Final class names.
- Final skill tree structure.
- Maximum individual skill levels.
- Exact damage formulas.
- Attribute conversion values.
- Damage mitigation formulas.
- Critical strike mechanics.
- Resistance caps beyond the 75 % default (P2.1 spec).
- Status effects (ailment effects).
- Item modifier values (pools, structure and tier rules implemented in P2.1; all numbers preliminary).
- Exact affix capacities and rare count weights (P2.1 values preliminary).
- Exact rarity and drop rates.
- Divine item functionality (the "Divine" rarity vs. T0 tier naming – see ITEMIZATION_DESIGN.md open questions).
- Celestial Ascension numbers: wing stats, success rates, costs, downgrade/protection rules, material names and sources (WING_PROGRESSION_DESIGN.md §12).
- Crafting currencies.
- Inventory layout.
- Equipment class restrictions.
- Abyss entry costs.
- Final Abyss scaling formulas.
- Multiplayer death rules.
- Failed encounter loot rules.
- Trade and SSF migration rules.
- Final monetization products.
- Player character appearance (Phase 1 uses the player's own Roblox avatar).
