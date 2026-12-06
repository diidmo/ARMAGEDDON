# ARMAGEDDON

A celestial dark-fantasy Roblox ARPG inspired by Hero Siege and Path of Exile. Angels versus demons during Armageddon: fast four-act campaign, levels 1–255, and an infinitely scaling endgame, The Abyss.

**Status:** Phase 1 (core prototype) approved. Phase 2: **P2.1 – Item Foundation approved**; **P2.2 – Inventory & Equipment implemented, awaiting testing in Studio**: inventory and equipment window (**I**), equipped items change character stats, Studio test tools under **F4** → Items & Equipment. Items are kept for the session only (no saving yet) and do not drop from enemies yet (P2.3). See [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).

## Documentation

| Document | Contents |
|---|---|
| [docs/GAME_DESIGN.md](docs/GAME_DESIGN.md) | Approved game design |
| [docs/TECHNICAL_DESIGN.md](docs/TECHNICAL_DESIGN.md) | Architecture, networking, security, conventions |
| [docs/ROADMAP.md](docs/ROADMAP.md) | Phases and milestones |
| [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) | Current status, test record, known issues |
| [docs/BALANCE.md](docs/BALANCE.md) | Formulas and balancing values |
| [docs/ITEMIZATION_DESIGN.md](docs/ITEMIZATION_DESIGN.md) | Items, uniques and runes (T5–T0); §10 = P2.1 item foundation; §12 = P2.2 inventory & equipment |
| [docs/WING_PROGRESSION_DESIGN.md](docs/WING_PROGRESSION_DESIGN.md) | Celestial Ascension – permanent wing progression – design only |
| [docs/ART_DIRECTION.md](docs/ART_DIRECTION.md) | Art direction, asset workflow and the planned Art Pass A1 |
| [CHANGELOG.md](CHANGELOG.md) | Significant changes |
| [CLAUDE.md](CLAUDE.md) | Instructions for Claude sessions |

## Getting started (Windows)

You need: [GitHub Desktop](https://desktop.github.com/), [Rojo 7.7.1](https://github.com/rojo-rbx/rojo/releases) (CLI) and the matching **Rojo plugin** in Roblox Studio (`rojo plugin install`, with Studio closed).

1. **Download the project:** GitHub Desktop → *File → Clone repository* → `diidmo/ARMAGEDDON`.
2. **Get the newest version later:** select the repository, click **Fetch origin**, then **Pull origin**.
3. **Start Rojo:** in GitHub Desktop choose *Repository → Open in Command Prompt* (or open PowerShell in the project folder) and run `rojo serve`. Leave the window open (port `34872`).
4. **Open Roblox Studio** → *New* → **Baseplate**.
5. **Connect:** *Plugins* tab → **Rojo** → **Connect**. Code appears in *ReplicatedStorage › Shared*, *ServerScriptService › Server* and *StarterPlayer › StarterPlayerScripts › Client*.
6. **Play:** press **Play** (F5). Open *View* → **Output** for log messages.

Save test places *outside* the repository folder. **Never edit the synced scripts inside Studio** – Rojo overwrites them; code changes happen in the repository.

## Developer tools (optional)

Install [Rokit](https://github.com/rojo-rbx/rokit), then run `rokit install` in the repo folder to get the pinned Rojo, Lune, StyLua and Selene versions (`rokit.toml`).

```powershell
lune run tests/run   # unit tests
stylua src tests     # format code
selene src           # lint
```

These same checks run automatically on GitHub (Actions → CI) for every push.
