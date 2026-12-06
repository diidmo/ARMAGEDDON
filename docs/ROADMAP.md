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

## Phase 2 – Items & Build Diversity (in preparation – not started)

- The detailed itemization design is finalized with the owner first; implementation starts only with the **P2.1 implementation specification**.
- Basis: the approved `docs/ITEMIZATION_DESIGN.md` (T5–T0 unique and rune hierarchy; only T0 runes are called Divine Runes), preserved unchanged.
- Prerequisites and security requirements: `docs/PHASE1_REPORT.md` §10 and `TECHNICAL_DESIGN.md` §5 (future economy security).
- **P2.1** – ordinary itemization foundations (specification pending). Must stay compatible with the separate permanent Wings slot (WING_PROGRESSION_DESIGN.md §11); does **not** implement wing progression.
- **Celestial Ascension** – permanent wing progression (tiers T5 Awakened → T0 Divine Wings, +0 to +9, account-bound materials, atomic server-side upgrades) as **its own Phase 2 milestone**; number and order set in the Phase 2 plan. Design: `docs/WING_PROGRESSION_DESIGN.md` (approved 2026-12-06, values preliminary). Not started.
- The phase list below predates this decision; its item/loot/character-system scope will be reconciled with the P2.1 specification.

## Deferred to Alpha (outstanding, not performed)

- M10 benchmarks B1–B18 and recorded measurements against the preliminary performance goals.
- Lifecycle / memory profiling (L1) across repeated encounter cycles.
- Multiplayer validation (2 and 4 players, late join, leaving mid-combat) – DEVELOPMENT.md → Multiplayer test plan.
- Production security testing (movement abuse, malformed remotes, rate-limit abuse in a published place).

## Later phases (from GDD, not started)

- **Phase 2 – Character Systems:** (itemization and rune design drafted in docs/ITEMIZATION_DESIGN.md, not implemented) class selection, attribute allocation and derived stats (prototype done in M6), skill points/allocation, active skill system, cooldowns, mana costs, initial class abilities.
- **Phase 3 – Loot and Equipment:** base items, rarity, affixes, generation, drops, inventory, equipment, tooltips, equipment stats.
- **Phase 4 – Combat Expansion:** more abilities, crits, resistances, defenses, status effects, projectile behaviors, minions, elites, boss mechanics.
- **Phase 5 – Campaign:** Celestial Sanctuary, zones, four acts, bosses, rewards, endgame unlock.
- **Phase 6 – The Abyss:** procedural nodes, map, instances, depth scaling, persistence, encounter types, bosses, failure/retry, rewards.
- **Phase 7 – Crafting and Economy:** currency, vendors, stash, crafting, trading, SSF restrictions, secure transactions.
- **Phase 8 – Multiplayer and Persistence:** parties, scaling, loot distribution, DataStore saving, validation, migration, disconnects, exploit testing. (Multiplayer-compatible architecture is considered from Phase 1.)
- **Phase 9 – Polish and Release:** animations, SFX, VFX, final UI, optimization, balance, bugs, accessibility, cosmetics, monetization.
