# ARMAGEDDON

A celestial dark-fantasy Roblox ARPG inspired by Hero Siege and Path of Exile. Angels versus demons during Armageddon: fast four-act campaign, levels 1–255, and an infinitely scaling endgame, The Abyss.

**Status:** Phase 1 (core prototype), milestone M0 – project setup. See [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).

## Documentation

| Document | Contents |
|---|---|
| [docs/GAME_DESIGN.md](docs/GAME_DESIGN.md) | Approved game design |
| [docs/TECHNICAL_DESIGN.md](docs/TECHNICAL_DESIGN.md) | Architecture, networking, security, conventions |
| [docs/ROADMAP.md](docs/ROADMAP.md) | Phases and milestones |
| [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) | Current status, test record, known issues |
| [docs/BALANCE.md](docs/BALANCE.md) | Formulas and balancing values |
| [CHANGELOG.md](CHANGELOG.md) | Significant changes |
| [CLAUDE.md](CLAUDE.md) | Instructions for Claude sessions |

## Getting started (Windows)

You need: [Git for Windows](https://git-scm.com/download/win), [Rojo 7.7.1](https://github.com/rojo-rbx/rojo/releases) (CLI) and the **Rojo plugin** in Roblox Studio.

1. **Download the project.** Open *PowerShell* and run:
   ```powershell
   cd $HOME\Documents
   git clone https://github.com/diidmo/ARMAGEDDON.git
   cd ARMAGEDDON
   ```
   Later, to get the newest version: `git pull` inside the `ARMAGEDDON` folder.
2. **Start Rojo** in the same window:
   ```powershell
   rojo serve
   ```
   Leave this window open. It should say it is listening on port `34872`.
3. **Open Roblox Studio** → *New* → **Baseplate**.
4. **Connect:** *Plugins* tab → **Rojo** → **Connect**. The code now appears in *ReplicatedStorage › Shared*, *ServerScriptService › Server* and *StarterPlayer › StarterPlayerScripts › Client*.
5. **Play:** press **Play** (F5). Open *View* → **Output** to see the log messages.
6. Save the place anywhere *outside* the repository folder if you want (e.g. `Documents\ARMAGEDDON-dev.rbxl`). The code always comes from the repository.

**Never edit the synced scripts inside Studio** – Rojo overwrites them. Code changes happen in the repository.

## Developer tools (optional)

Install [Rokit](https://github.com/rojo-rbx/rokit), then run `rokit install` in the repo folder to get the pinned Rojo, Lune, StyLua and Selene versions (`rokit.toml`).

```powershell
lune run tests/run   # unit tests
stylua src tests     # format code
selene src           # lint
```

These same checks run automatically on GitHub (Actions → CI) for every push.
