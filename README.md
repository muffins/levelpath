# LevelPath

A WoW Forever addon that plans the most XP-per-hour leveling route from your live character, re-plans
when you go off-route (dungeons, group play, level-ups), and tells you when to change zones. It only
shows information: every action in the game is still your own click or keypress.

Design doc: see the "Leveling Route Addon — Design Doc" artifact.

## Status

Milestones 1–4: skeleton and tests, data pipeline, zone advice, and step-by-step routing.

- **Step frame** (drag to move): the current step, the next three, zone advice, a status line with
  estimated XP/hour, an arrow with distance, and Skip / Replan buttons. Progress is worked out from
  your quest log every time, so detours, dungeons and /reload never desync it. With TomTom installed
  the waypoint goes to TomTom's arrow instead.
- **Re-planning**: a new route is built at first login, after a level-up, when the route is finished,
  when the zone advice points somewhere new, or on `/lp replan`. Otherwise the saved route is kept.
- **Commands**: `/lp` status, `/lp route` next steps, `/lp skip`, `/lp replan`, `/lp show`, `/lp hide`,
  `/lp zones` zone ranking, `/lp dump [label]` save context for tests, `/lp spec arms|fury|prot|auto`.
- **Not yet**: auto-accept/turn-in in quest dialogs, flight paths and hearthstone in routes, session
  XP/hour reports for tuning (milestones 5–6).
- **Unverified in game**: the frame layout, the built-in arrow's direction convention (TomTom is the safe
  choice until checked), and all time-model numbers.

## Layout

```text
addon/LevelPath/        the addon (Lua 5.1)
  Core/                 pure: namespace, utilities, event bus, scheduler
  Profiles/             the only code that knows specific classes, factions, races, game versions
  Model/                pure: PlayerContext
  Planner/              pure: eligibility, geography, quest estimates, zone scoring; never names a class or faction
  UI/                   step text and arrow math (pure), and the step frame
  App/                  Guide: connects planning to the frame, waypoint and arrow
  Adapters/             the only code that calls the WoW API, always through an injected `api` table
  LevelPath.lua         bootstrap
pipeline/               Python: QuestieDB export -> normalized data -> Lua data pack
tests/lua/              busted: unit/, contract/ (every profile), mocks/ (fake WoW API)
tests/python/           pytest
tools/                  bootstrap.py, test.py, deploy.py, addons_dir.py
build/                  generated output (git-ignored)
```

## Setup (Windows or Linux)

```sh
python tools/bootstrap.py     # creates .venv/ and .tools/lua51/ (Lua 5.1, busted, luacheck)
python tools/test.py          # luacheck + busted + ruff + pytest
python tools/test.py --watch  # rerun on every save
```

Building Lua needs a C compiler: gcc/make on Linux; on Windows the Visual Studio Build Tools
("Desktop development with C++"); run the bootstrap from a "Developer Command Prompt" if hererocks
cannot find the compiler.

## Install into the game

**From a release (any OS, no tools needed):** download `LevelPath-<version>.zip` from the repo's
Releases page and extract it into the AddOns folder below; it creates `LevelPath` and
`LevelPath_Data_Horde`. Restart the game. Releases are built by the `package` workflow whenever a
`v*` tag is pushed (or run it by hand from the Actions tab), from the QuestieDB commit in `questiedb.ref`.

**From this repo:**

```sh
python tools/deploy.py --dry-run   # show what would be copied
python tools/deploy.py             # copy addon/LevelPath* and build/addon/LevelPath* into AddOns
```

The AddOns folder is found in this order: `--addons-dir PATH`, the `LEVELPATH_ADDONS_DIR` environment
variable, then the default:

- Windows: `C:\Program Files\Blizzard\World of Warcraft\_forever_\Interface\AddOns`
- Linux (Steam/Proton): `~/.local/share/Steam/steamapps/compatdata/3356947353/pfx/drive_c/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns`

Deploy only writes folders named `LevelPath*` and never touches other addons.
`python tools/package.py` builds the same zip locally into `dist/`.

## Building a data pack

Quest data comes from [QuestieDB](https://github.com/Questie/QuestieDB), which already includes WoW
Forever's changes. Use a separate checkout at a pinned commit (its hash is recorded in the pack):

```sh
git clone https://github.com/Questie/QuestieDB.git ../QuestieDB
# In the QuestieDB checkout, produce the merged Forever export (writes src/corrections/Forever/combined/):
#   lua tools/export-forever.lua --include-authored
# Then, from this repo:
.venv/bin/python -m levelpath_pipeline build --questiedb ../QuestieDB --faction Horde
```

On Windows use `.venv\Scripts\python`. `--run-export` runs QuestieDB's exporter for you with this
repo's Lua. The pack is written to `build/addon/LevelPath_Data_Horde/` (about 2.6 MB for Horde) and
`tools/deploy.py` installs it with the addon. `build/` is not committed, so build the pack on each
machine you deploy from (or copy the folder over).

## Conventions

- Pure modules take everything they need as arguments; tests load the addon in `.toc` order into a fresh
  namespace (`tests/lua/helpers/addon.lua`) and drive the WoW API through `tests/lua/mocks/wow_api.lua`.
- `tests/lua/unit/architecture_guard_spec.lua` fails if a pure module touches the WoW API or if
  `Planner/` names a specific class, faction, race or spec.
- `tests/lua/contract/profile_contract_spec.lua` runs against every registered profile automatically.
- Quest race masks exceed 32 bits on Forever (Skyborne); use `LP.Util.HasBit`, never `bit.band`.
- Numbers marked UNVERIFIED (mob XP, class timings) are first guesses to be checked against play.
