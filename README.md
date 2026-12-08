# LevelPath

A WoW Forever addon that plans the most XP-per-hour leveling route from your live character, re-plans
when you go off-route (dungeons, group play, level-ups), and tells you when to change zones. It only
shows information: every action in the game is still your own click or keypress.

Design doc: see the "Leveling Route Addon — Design Doc" artifact.

## Status

Milestones 1–4: skeleton and tests, data pipeline, zone advice, and step-by-step routing.

- **Guide frame** (drag to move): the current quest's title as a heading with a plain instruction
  under it ("Turn it in to Grunt Logmar (52, 31)."), then a checklist for the current stop (a quest
  giver, or an area of objectives). The current step is yellow, finished ones are struck through,
  and later stops follow as "Then: turn in 2, accept 3 at ..." lines. The route respects the quest
  log's size, so it sends you back to turn in before taking more. Also: zone advice, estimated
  XP/hour, an arrow with distance, Skip / Replan, and a `-` button that collapses the frame to its
  title bar. Progress comes from your quest log on every quest-log update, so the guide moves on by
  itself, and detours, dungeons and /reload never desync it. With TomTom installed the waypoint goes
  to TomTom's arrow instead.
- **Planning ahead**: routes predict your XP step by step, so they run past the next level and pick up
  quests that open at a level you will reach on the way (behind a "Reach level N" step that is skipped
  when you are on track).
- **Re-planning**: a new route is built at first login, when the route is finished, when you get well
  ahead of its XP prediction (a dungeon, a group; checked when you leave the instance), when the zone
  advice points somewhere new, when the data pack changes, or on `/lp replan`. Levelling up along the
  route keeps it. Objective progress alone never re-ranks zones.
- **Commands**: `/lp` status, `/lp route` next steps, `/lp skip`, `/lp replan`, `/lp show`, `/lp hide`,
  `/lp min` collapse/expand, `/lp zones` zone ranking, `/lp dump [label]` save context for tests,
  `/lp dump clear`, `/lp spec arms|fury|prot|auto`.
- **Places and solo play** (0.5.1): step text names the town or area ("from X at Crossroads (52, 31)"); the
  arrow and distance stay on the title bar when the frame is minimized; dungeon and elite quests are never
  routed, even ones already in your log (a chat line lists them), except to turn in finished ones.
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
  Format/               pure: step text, zone report, arrow math, the guide panel model
  UI/                   the guide frame (draws a Format/Panel model)
  Adapters/             the only code that calls the WoW API, always through an injected `api` table
  Integrations/         optional addons (TomTom)
  App/                  Runtime (refresh, data, zone planning), Guide (route + frame), Commands (/lp)
  LevelPath.lua         bootstrap: wires game events to the app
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
("Desktop development with C++"). The bootstrap finds them with `vswhere`, so a normal terminal works.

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
repo's Lua, but only when the checkout is exactly the commit in `questiedb.ref` with no local changes
(it runs that repo's code; `--allow-unpinned` overrides after you have reviewed it). The pack is written to `build/addon/LevelPath_Data_Horde/` (about 2.6 MB for Horde) and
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
