# ARMAGEDDON – Development Log

## Current status

- **Phase:** 1 – Core Prototype
- **Milestone:** M0 complete in the repository, **awaiting local verification by the project owner**. M1 not started (requires approval).

## Completed work

### M0 – Project setup and documentation (2026-12-05)

- Rojo project (`default.project.json`) mapping `src/shared`, `src/server`, `src/client`.
- Toolchain configs: `rokit.toml`, `stylua.toml`, `selene.toml`, `.luaurc`, `.gitignore`.
- CI workflow: StyLua check, Selene lint, Lune unit tests, `rojo build`.
- Server bootstrap with explicit service order (Init → Start) and `PlayerDataService` (in-memory profiles).
- Client bootstrap.
- Versioned save schema (`Shared/Data/SaveSchema`, version 1) with migration framework.
- Lune test runner (`tests/run.luau`) and SaveSchema tests.
- Documentation set and CLAUDE.md.

## Testing record

| Date | What | How | Result |
|---|---|---|---|
| 2026-12-05 | StyLua format check, Selene lint, Lune unit tests (8 SaveSchema tests), `rojo build` | GitHub Actions CI | **Passed** (first two runs failed on one formatting issue and a missing `build/` folder; both fixed) |
| 2026-12-05 | Studio sync and bootstrap | Owner, locally | **Pending** |

## Known issues

- Studio sync and bootstrap logs not yet verified locally (owner).
- Tools cannot be run inside Claude's cloud container; Claude relies on CI for automated checks.

## Performance measurements

None yet (M10).
