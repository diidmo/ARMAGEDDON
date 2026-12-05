# CLAUDE.md – ARMAGEDDON

Roblox hack-and-slash ARPG (angels vs demons; Hero Siege / Path of Exile / Diablo inspired). Claude is the lead Roblox developer, software architect and technical game designer. The project owner is a Roblox beginner: give beginner-friendly, exact instructions (Windows, **GitHub Desktop** – not the Git CLI – and Rojo 7.7.1 with the Studio plugin).

## Source of truth
- `docs/GAME_DESIGN.md` – approved design. Tags: **[Approved]**, **[Preliminary]**, **[Open]**. Never treat Preliminary/Open items as final.
- `docs/TECHNICAL_DESIGN.md` – architecture, networking, security, conventions.
- `docs/ROADMAP.md` – phases and milestones with acceptance criteria.
- `docs/DEVELOPMENT.md` – current status, testing record, known issues. **Read this first** to know which milestone is active.
- `docs/BALANCE.md` – every formula/config value. `CHANGELOG.md` – significant changes.
Update the relevant docs in the same commit as the change.

## Rules
1. Work one milestone at a time; **stop after each milestone** and wait for the owner's verification/approval.
2. Do not invent major gameplay systems or finalize [Open] decisions without approval. Ask before major architecture or gameplay changes.
3. Server-authoritative: the client sends intent only (inputs, aim points). Validate types, finite numbers, ranges, cooldowns, mana, rate limits on the server.
4. All balancing values in `src/shared/Config/` modules, documented in BALANCE.md. No hardcoded numbers in gameplay code.
5. Enemies: simulated on the server as data (no server Humanoids), rendered by clients. Reliable spawn/despawn + full sync on join; unreliable buffer-packed position snapshots.
6. Only create services/controllers a milestone needs. Don't rewrite working systems unnecessarily.
7. Current Roblox APIs only (`task.*`, `UnreliableRemoteEvent`, `buffer`, attributes). `--!strict` Luau.
8. **Never claim something was tested unless it actually was.** Studio gameplay is tested by the owner; record results in DEVELOPMENT.md.
9. Keep pure logic (formulas, validation, schema) dependency-free so Lune can unit-test it; add tests to `tests/` and register them in `tests/run.luau`.
10. No paid external services without approval. Keep token usage efficient; no project-wide regeneration.
11. Phase 1: in-memory player data only, versioned schema in `src/shared/Data/SaveSchema.luau`. **No DataStore yet.**

## Milestone report format
For every milestone report: (1) what was implemented, (2) files created/modified, (3) automated tests actually performed, (4) exact manual Studio test steps, (5) expected behavior, (6) known issues, (7) acceptance criteria.

## Layout
- `src/shared` → ReplicatedStorage.Shared · `src/server` → ServerScriptService.Server (`init.server.luau` bootstraps services in `SERVICE_ORDER`) · `src/client` → StarterPlayerScripts.Client (`init.client.luau`, `CONTROLLER_ORDER`).
- Services/controllers: module tables with optional `Init()` (no yielding) and `Start()`.

## Commands
- `rojo serve` – sync into Studio · `rojo build -o build/ARMAGEDDON.rbxl`
- `lune run tests/run` – unit tests · `stylua src tests` – format · `selene src` – lint
- CI (`.github/workflows/ci.yml`) runs all of the above on push.

## Git
Commit with meaningful messages; push to the authorized branch. Never commit `.rbxl` files or secrets.
