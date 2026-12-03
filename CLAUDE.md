# LevelPath: notes for Claude Code

A WoW Forever addon (Lua 5.1) plus a Python data pipeline. It ranks zones by XP/hour, routes quests
step by step, and re-plans from the live character. The owner plays a level 26 Tauren Protection
warrior (Horde) on WoW Forever, mostly on Windows, sometimes on Linux.

**Read `docs/SESSION_HANDOFF.md` first**: it carries the history, decisions, verified facts, open
questions and next steps from the session that built milestones 1–4.

## Commands (Windows or Linux)

```sh
python tools/bootstrap.py           # once: .venv/ + .tools/lua51 (Lua 5.1, busted, luacheck); installs the pipeline
python tools/test.py                # luacheck + busted + ruff + pytest; must be green before any commit
python tools/test.py --watch        # rerun on save
python -m levelpath_pipeline build --questiedb ../QuestieDB --faction Horde [--run-export]
python tools/deploy.py [--dry-run]  # copy addon + pack into AddOns (--addons-dir, then LEVELPATH_ADDONS_DIR, then OS default)
python tools/package.py             # dist/LevelPath-<version>.zip (reproducible)
```

Use the venv's Python (`.venv\Scripts\python` on Windows, `.venv/bin/python` on Linux).

**Windows box notes:** the shell is PowerShell 7 with native *nix tools (busybox-w32, uutils coreutils/diffutils,
ripgrep, fd, jq, less, gh via winget; `~/.config/powershell/nix-shell.ps1`). Git Bash/MSYS does not work here
(system-wide mandatory ASLR breaks its fork emulation); don't try to fix that with ASLR exemptions. Bootstrap builds
Lua with MSVC (found via vswhere). Claude Code's environment sets `NoDefaultCurrentDirectoryInExePath=1`, which breaks
hererocks' `install.bat`: run the bootstrap from a normal terminal if it complains. Defender Controlled Folder Access
blocks Claude from writing under `Documents\`. `--run-export` refuses a QuestieDB checkout that is not exactly
`questiedb.ref` with a clean tree (`--allow-unpinned` overrides).

## Rules that keep the design intact

- **Layering:** `Core/`, `Model/`, `Profiles/`, `Planner/` and `Format/` (text and display models, e.g. `Panel.lua`)
  are pure Lua with no WoW API. Only `Adapters/`, `Integrations/` (optional addons such as TomTom), `UI/`, `App/` and
  `LevelPath.lua` touch the game, always through an injected `api` table (`_G` in game, a mock in tests).
  Pure code and adapters never reach into the running app (`LP.runtime`, `LP.App`, `LP.Guide`).
  `tests/lua/unit/architecture_guard_spec.lua` enforces all of this.
- **App:** `App/Runtime.lua` (refresh, context diff, data pack, zone planning), `App/Guide.lua` (route + frame),
  `App/Commands.lua` (`/lp`). `LevelPath.lua` only wires events. Modules talk over the bus (`LP_CONTEXT_UPDATED`,
  `LP_ZONES_UPDATED`, `LP_REPLAN_REQUESTED`), not by calling each other. Progress-only changes (objective counts,
  XP) redraw the guide without re-scoring zones (`Context.Diff` / `Context.ChangesPlan`).
- **SavedVariables** have a schema (`Store.SCHEMA_VERSION`); a format change needs a `Store.MIGRATIONS[n]` entry.
  Saved routes are checked with `Route.IsWellFormed` and carry the data pack id they were planned from.
- **Data pack schema:** `DataPack.SCHEMA` must equal `PACK_SCHEMA` in `pipeline/levelpath_pipeline/emit_lua.py`.
- **No class/faction/race/spec names in `Planner/`.** Class behavior goes in `Profiles/Class/*` (built with
  `LP.ClassBase.Make`); every profile is checked by `tests/lua/contract/profile_contract_spec.lua`.
- **Race masks exceed 32 bits** (Skyborne uses bits 32/33): use `LP.Util.HasBit`, never `bit.band`.
- **New Lua files must be listed in `addon/LevelPath/LevelPath.toc`** (`toc_spec` checks both directions).
- **Tests first** for planner and profiles; the owner wants broad unit-test coverage so iteration stays safe.
  Real-data checks: `tests/lua/scenarios/real_pack_spec.lua` (needs a built pack; pending otherwise).
  Fixtures: `tests/lua/fixtures/barrens_world.lua` (hand-checked numbers; `F.geometry()` returns a fresh table:
  never share mutable fixture tables between tests). Fake client: `tests/lua/mocks/wow_api.lua`.
- **Never automate gameplay** (movement, targeting, casting, looting). The addon only shows information.
- Numbers marked UNVERIFIED (mob XP formula, kill times, objective counts, run speed, arrow direction) are guesses
  until checked in game; do not present them as facts.
- **Version** lives in both `LevelPath.toc` (`## Version`) and `Core/Init.lua` (`LP.version`); a test checks they match.

## Workflow

- Work on a feature branch, open a PR, wait for CI (Ubuntu + Windows) to pass; the owner merges.
- Commit messages end with the Co-Authored-By line from the session's attribution settings.
- Releases: push a `v*` tag; `.github/workflows/package.yml` rebuilds from QuestieDB at `questiedb.ref` and
  attaches the zip to a (private) pre-release.
- If `gh` fails with 401 on Linux, an invalid `GITHUB_TOKEN` env var is shadowing the keyring login: run
  `env -u GITHUB_TOKEN gh ...`.
