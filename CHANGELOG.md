# Changelog

All significant changes. Format loosely follows [Keep a Changelog](https://keepachangelog.com/).

## [Unreleased]

### Added (M3)
- Holy Bolt (LMB, hold to cast): server-authoritative cast pipeline, central swept-collision projectile simulation, damage rolls with critical strikes.
- Damageable-target interface (`TargetRegistry`) and Studio-only training dummies.
- Client prediction with reconciliation, cast flash, impacts, crit bursts and damage numbers; character faces the aim while casting.
- HUD LMB slot: cooldown sweep, insufficient-mana/dead tint, refusal flash. Dev panel: Reset Dummies.

### Changed (M3)
- `InputController` now owns all raw input; `MovementController` reads keys from it (same chat-safe rules as the M2 fix).

### Fixed
- M1 bug: typing WASD in Roblox chat moved the character.

### Added
- M2: server-authoritative health, mana, regeneration, death and respawn (`CharacterService`, `ResourcePool`).
- M2: dark-fantasy HUD – health/mana orbs, six-slot hotbar, class and level, XP bar, death countdown.
- M2: Studio-only developer test panel.
- M1: fixed isometric camera with configurable pitch, yaw, FOV, zoom limits and smoothing; mouse-wheel zoom.
- M1: screen-relative WASD movement with normalized diagonals; jumping disabled; shift-lock disabled.
- M1: mouse ground aiming (`AimController.GetAimPoint`) and Studio-only developer aim marker.
- M1: `IsoMath` pure math module with unit tests.
- M0: project structure, Rojo configuration, toolchain configuration (Rokit, StyLua, Selene, Luau strict mode).
- M0: server and client bootstrap; in-memory `PlayerDataService`; versioned save schema v1 with migrations.
- M0: Lune unit test runner and SaveSchema tests; GitHub Actions CI.
- M0: documentation – GAME_DESIGN, TECHNICAL_DESIGN, ROADMAP, DEVELOPMENT, BALANCE, CLAUDE.md, README.
