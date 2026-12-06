# ARMAGEDDON – Roadmap

Rule: build a small, functional vertical slice before expanding. Stop after each milestone for verification.

## Phase 1 – Core Prototype ✅ Approved for continued development (2026-12-06)

Goal: prove that movement, combat and enemy interactions feel good, with one class in a small arena.

| # | Milestone | Status | Acceptance criteria |
|---|---|---|---|
| M0 | Project setup and documentation | ✅ Approved | Repo structure, docs, Rojo config, toolchain config, CI, unit tests. `rojo serve` syncs into Studio; Play shows bootstrap logs with zero errors. |
| M1 | Isometric camera, movement, aiming | ✅ Approved | Fixed configurable camera (pitch, yaw, distance, FOV, zoom limits, smoothing) keeps the character centred; mouse-wheel zoom within limits; W moves up-screen; diagonals not faster; no right-click rotation; no jumping; ground aim point within 1 stud of cursor on flat ground, also while moving; everything still works after respawn; dev aim marker (Studio only). |
| M2 | Health, mana, HUD | ✅ Approved | Chat no longer moves the character; M1 still works; server-owned HP/mana with regen, clamped to 0..max; regen stops while dead with no duplicate loops; death and respawn work; HUD (orbs, hotbar, level, class, XP bar) updates accurately and survives respawn without duplicates; Studio-only dev test panel; no red errors; CI passes. |
| M3 | Holy Bolt projectile combat | ✅ Approved | Character faces the aim point while casting; hold LMB casts continuously per cast speed and cast interval (basic attacks cost no mana, changed at M3 approval); local visual same frame; server rejects invalid/spammed casts; swept collision hits first enemy; expires at max range. |
| M4 | Enemy system, Lesser Demon, Infernal Arena | ✅ Functionally approved (17 tests passed; dummies, multiplayer and performance benchmarks not yet tested) | Holy Bolt costs 0 mana; 200×200 Infernal Arena built from code; waves 5/10/15… (wave 10 = 50) with UI and reset on death; Lesser Demon chases nearest living player with separation, telegraphed avoidable melee (0.5 s wind-up), dies in 2–3 bolts; server data enemies, reliable spawn/despawn + unreliable snapshots, late-join sync, no ghosts/duplicates; pooled client models; Studio dev spawn 25/50/100, clear, restart. Full list: DEVELOPMENT.md → M4 acceptance criteria. |
| M5 | Flame of Judgment (revised: auto-targeted divine beam) + skill resolution layer | ✅ Approved (all 21 manual test categories passed) | Arena visibility improved; RMB casts a sky beam on a uniformly random enemy within 60 studs (no nearest/cursor priority); 100% primary + 30% splash in 8 studs (not on its own primary); additional targets = distinct beams; increased AoE scales area (√ rule); no-target casts cost nothing; mana/cooldown enforced; Holy Bolt free; LMB+RMB together; independent HUD feedback; pending strikes cleaned on death/reset. Full list: DEVELOPMENT.md → M5 acceptance criteria. |
| M6 | Experience, leveling, attributes, character statistics | ✅ Functionally approved (22 of 23 manual categories passed; XP eligibility of dummies/dev spawns not yet tested) | Levels 1–255 with configurable preliminary XP curve, carry-over and multi-level rewards; +3 attribute / +1 skill point per level; monster level = wave with separate health/damage/XP scaling; XP only from eligible kills (killing blow, no dummies/dev spawns), kept on death; manual attribute allocation (server-validated, atomic); single derived-stat calculation feeding SkillResolver once (Intelligence scales Holy Bolt and Flame of Judgment, splash not doubled); character panel (C); level-up refill, banner, beam and ring; HUD XP percentage/tooltip/MAX LEVEL/points badge; Studio dev commands; save schema v2 (memory only). Full list: DEVELOPMENT.md → M6 acceptance criteria. |
| M7 | Dodge, movement validation, Infernal Imp | ✅ Approved (all categories passed; dodge direction verified in the M8 run; multiplayer untested) | Space dodge 15 studs / 0.15 s / 2 s cooldown / 0 mana / no i-frames (WASD or facing direction, no auto-repeat), server-validated with swept collision and client prediction; movement validation foundation (budget model, no false positives, full hardening M10); Infernal Imp ranged demon (keeps ~25 studs, telegraphed 0.6 s wind-up, dodgeable 35 studs/s fireballs, no friendly fire); mixed waves (~20% imps from wave 3); HUD Space indicator; Studio dev commands. Full list: DEVELOPMENT.md → M7 acceptance criteria. |
| M8 | Boss: The Gatekeeper | ✅ Approved (all 33 manual categories passed; multiplayer, late join and performance untested) | Reusable boss framework (attack definitions, scheduler, windup/execute/recovery, health phases, summons, encounter completion, boss HUD); The Gatekeeper (level 10, 2,000 HP, ×10 XP, 7 studs/s): Infernal Slam (12-stud circle), Crescent Cleave (120° cone), Infernal Nova (16 projectiles), Summon Legion at 70% and 30%; phase III faster attacks and movement; wave 10 → boss → victory; Studio boss commands. Full list: DEVELOPMENT.md → M8 acceptance criteria. |
| M9 | Summon redesign, arena polish, VFX, audio, visual quality | ✅ Functionally approved (visuals approved; audio approved after M9.1) | Summon Legion in a radius-18 circle around the boss (server-validated positions near walls/corners, fixed once started) with lava vortices and eruptions synchronised with the spawns, cancelled on boss death/reset; animated lava, portals, crystals, embers and ash; improved Holy Bolt, Flame of Judgment, hit/death, dodge, level-up and boss effects; audio architecture (categories, settings panel, pooled one-shots, ambience, boss music, all 28 owner-supplied assets); Low/Medium/High cosmetic quality presets; Runes/item-tier design docs (Phase 2, not implemented). Full list: DEVELOPMENT.md → M9 acceptance criteria. |
| M9.1 | Audio fix and mixing | ✅ Functionally approved (player: everything works; mixer/diagnostics covered by the general approval only) | Character-based listener and rolloff profiles, per-asset base volumes, priorities with slot eviction, ducking, BossDeath → Victory sequencing, Studio Audio Mixer and audio debug log. |
| M10 | Performance, security, multiplayer validation | ✅ Approved (light playtest; benchmarks, memory profiling, multiplayer and production security testing postponed to Alpha – outstanding) | Studio Performance Panel and report export; repeatable benchmarks (50/100/200/400 Demons/Imps/Mixed, FoJ +5 targets, large AoE, boss summons, 30/60 s windows, warm-up); lifecycle cleanup test; projectile-loop reentrancy fix; bounded damage-number traffic; remote audit and id length checks; vertical/non-finite movement checks; future economy security requirements; Phase 1 completion report (docs/PHASE1_REPORT.md). Full list: DEVELOPMENT.md → M10 acceptance criteria. |

## Visual-polish backlog (owner request at M4 review) – addressed in M9

- Animated lava (flowing/pulsing moat and cracks).
- Improved materials for floor, walls and portals.
- Animated portals (swirling surface, pulsing light).
- Glowing floor cracks with subtle animation.
- Environmental particles (embers, ash, smoke).
- Improved environmental audio (lava, wind, portal hum).
- Full arena redesign only after core gameplay is settled (M4 got a small configurable lighting fix only).
- M9 covered: animated lava (pulse, streams, bubbles, eruptions), improved materials, animated portals, pulsing cracks, embers and ash, ambience hooks (lava, portals – asset ids still empty). Still open: authored art, real audio assets, wind ambience.

## Phase 2 – Items & Build Diversity (started 2026-12-06)

Fix after P2.1 (not a milestone): Roblox's default character sounds (footsteps etc.) disabled – DEVELOPMENT.md.

This milestone list (from the P2.1 specification §25) **supersedes** the older Phase 2/3 entries under "Later phases". Basis: `docs/ITEMIZATION_DESIGN.md` (T5–T0 unique/rune hierarchy preserved; §10 = P2.1), `docs/WING_PROGRESSION_DESIGN.md`, security requirements `TECHNICAL_DESIGN.md` §5 and `PHASE1_REPORT.md` §10. Stop after each milestone for owner approval.

| # | Milestone | Status | Scope / acceptance criteria |
|---|---|---|---|
| P2.1 | Item Foundation | ✅ Approved 2026-12-06 (eight tested categories passed; individual criteria not reported one by one) | Item definitions, 40 bases, instances with server ids, rarities Normal/Magic/Rare/Unique, item level 1–255, requirements, quality 0–20 %, implicits, prefixes/suffixes with category capacities, affix tiers T5–T1 (T0 reserved), modifier groups and tags, weighted generation, local stat calculation, validation, versioned serialization (no reroll on load), stat aggregation sources, Studio-only Item Inspector; UI design system, redesigned developer dashboard (8 tabs) and settings (5 categories). Full list: DEVELOPMENT.md → P2.1 acceptance criteria. |
| P2.2 | Inventory & Equipment | Implemented 2026-12-06 – **awaiting owner testing in Studio** | 60-slot server-authoritative inventory, atomic equip/unequip/move/swap/sort, requirements (least fixed point), weapon rules, session save schema v3 with quarantine, stat integration (functional subset), inventory window (I) with drag-and-drop, right-click, tooltips, Alt advanced info, Shift comparison, search/filter, character panel update, Studio dev tools. Full list: DEVELOPMENT.md → P2.2 acceptance criteria. Do not start P2.3 before approval. |
| P2.3 | Loot Generation & Filters | Not started | Drops from enemies/bosses, area-level item levels, loot labels, loot filters. |
| P2.4 | Crafting | Not started | Crafting currencies and atomic crafting (economy requirements §5). |
| P2.5 | Unique Items | Not started | Unique pool with tiers T5–T0, unique mechanics, drop weights. |
| P2.6 | Runes | Not started | Rune sockets on skills, T5 Lesser … T0 Divine Runes. |
| P2.7 | Passive & Skill Trees | Not started | Passive tree and class skill trees as modifier sources. |
| P2.8 | Celestial Ascension | Not started | Permanent wing progression (WING_PROGRESSION_DESIGN.md; proposed defaults in ITEMIZATION_DESIGN §11). |
| P2.9 | Build Integration | Not started | All sources (items, runes, passives, wings) through StatAggregator into combat; build balancing pass. |

### Art Pass A1 (separate milestone, not started)

Independent of the P2 numbering; scheduled by the owner. Arena architecture, organic rock meshes, floor textures, directional flowing lava and lava waterfalls, detailed enemies, equipment models, item icons, wing models and animations. Workflow and rules: `docs/ART_DIRECTION.md`.

## Deferred to Alpha (outstanding, not performed)

- M10 benchmarks B1–B18 and recorded measurements against the preliminary performance goals.
- Lifecycle / memory profiling (L1) across repeated encounter cycles.
- Multiplayer validation (2 and 4 players, late join, leaving mid-combat) – DEVELOPMENT.md → Multiplayer test plan.
- Production security testing (movement abuse, malformed remotes, rate-limit abuse in a published place).

## Later phases (from GDD, not started; numbering kept from the original list)

- ~~Phase 2 – Character Systems~~ and ~~Phase 3 – Loot and Equipment~~ (original GDD list): **superseded** by the Phase 2 milestone list P2.1–P2.9 above. Class selection, more active skills and initial class abilities not covered there will be scheduled with the owner.
- **Phase 4 – Combat Expansion:** more abilities, crits, resistances, defenses, status effects, projectile behaviors, minions, elites, boss mechanics.
- **Phase 5 – Campaign:** Celestial Sanctuary, zones, four acts, bosses, rewards, endgame unlock.
- **Phase 6 – The Abyss:** procedural nodes, map, instances, depth scaling, persistence, encounter types, bosses, failure/retry, rewards.
- **Phase 7 – Crafting and Economy:** currency, vendors, stash, crafting, trading, SSF restrictions, secure transactions.
- **Phase 8 – Multiplayer and Persistence:** parties, scaling, loot distribution, DataStore saving, validation, migration, disconnects, exploit testing. (Multiplayer-compatible architecture is considered from Phase 1.)
- **Phase 9 – Polish and Release:** animations, SFX, VFX, final UI, optimization, balance, bugs, accessibility, cosmetics, monetization.
