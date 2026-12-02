# LevelPath

A WoW Forever addon that plans the most XP-per-hour leveling route from your live character, re-plans
when you go off-route (dungeons, group play, level-ups), and tells you when to change zones. It only
shows information: every action in the game is still your own click or keypress.

Design doc: see the "Leveling Route Addon — Design Doc" artifact.

## Status

Milestones 1–3: skeleton and tests, data pipeline, and zone advice.

- In game: `/lp` prints your character context; `/lp zones` ranks zones by estimated XP per hour
  (including the trip there); advice to change zones is announced in chat when it changes, with the
  quests worth finishing first. `/lp dump [label]` saves your context for offline tests;
  `/lp spec arms|fury|prot|auto` overrides spec detection.
- Pipeline: reads QuestieDB's merged Forever export and zone data and writes a load-on-demand data pack.
- Not yet: step-by-step routing and the on-screen frame (milestone 4).

## Layout

```text
addon/LevelPath/        the addon (Lua 5.1)
  Core/                 pure: namespace, utilities, event bus, scheduler
  Profiles/             the only code that knows specific classes, factions, races, game versions
  Model/                pure: PlayerContext
  Planner/              pure: eligibility, geography, quest estimates, zone scoring; never names a class or faction
  UI/                   pure formatting for chat output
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

```sh
python tools/deploy.py --dry-run   # show what would be copied
python tools/deploy.py             # copy addon/LevelPath* and build/addon/LevelPath* into AddOns
```

The AddOns folder is found in this order: `--addons-dir PATH`, the `LEVELPATH_ADDONS_DIR` environment
variable, then the default:

- Windows: `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns`
- Linux (Steam/Proton): `~/.local/share/Steam/steamapps/compatdata/3356947353/pfx/drive_c/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns`

Deploy only writes folders named `LevelPath*` and never touches other addons.

## Building a data pack

Quest data comes from [QuestieDB](https://github.com/Questie/QuestieDB), which already includes WoW
Forever's changes. Use a separate checkout at a pinned commit (its hash is recorded in the pack):

```sh
git clone https://github.com/Questie/QuestieDB.git ../QuestieDB
# In the QuestieDB checkout, produce the merged Forever export (writes src/corrections/Forever/combined/):
#   lua tools/export-forever.lua --include-authored
# Then, from this repo:
.venv/bin/python -m levelpath_pipeline build --questiedb ../QuestieDB --faction Horde --levels 20-40
```

On Windows use `.venv\Scripts\python`. `--run-export` runs QuestieDB's exporter for you with this
repo's Lua. The pack is written to `build/addon/LevelPath_Data_Horde/`.

## Conventions

- Pure modules take everything they need as arguments; tests load the addon in `.toc` order into a fresh
  namespace (`tests/lua/helpers/addon.lua`) and drive the WoW API through `tests/lua/mocks/wow_api.lua`.
- `tests/lua/unit/architecture_guard_spec.lua` fails if a pure module touches the WoW API or if
  `Planner/` names a specific class, faction, race or spec.
- `tests/lua/contract/profile_contract_spec.lua` runs against every registered profile automatically.
- Quest race masks exceed 32 bits on Forever (Skyborne); use `LP.Util.HasBit`, never `bit.band`.
- Numbers marked UNVERIFIED (mob XP, class timings) are first guesses to be checked against play.
