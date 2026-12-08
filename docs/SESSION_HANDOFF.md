# LevelPath: session handoff

Written 2026-12-02 at the end of the first development session (on Linux), so development can continue
in a new Claude Code session on another machine. It records what was decided and why, what has been
verified and where from, what is still a guess, and what comes next.

To continue: clone the repo, run `python tools/bootstrap.py`, then start `claude` in the repo and say
something like *"Read docs/SESSION_HANDOFF.md and CLAUDE.md, then let's continue with milestone 5."*

---

## 1. The goal and the owner's preferences

- Personal project: help the owner level faster on **WoW Forever** without breaking any rules or risking
  a ban. Their character is a **level 26 Tauren Protection warrior (Horde)**.
- WoW Forever is a Classic server, largely true to the original game with quite a few changes. Addons
  work exactly as in standard WoW (same rules, same install location). Questie supports it well.
- The addon must **optimize XP per hour**, tell you to **leave weak zones**, **re-plan from your real
  state** (after dungeons, group play, level-ups), and be **modular**: Horde warrior first, casters and
  Alliance later without rewriting the core. Solo leveling first; group play later.
- Cross-platform: the owner plays mostly on **Windows**, sometimes on **Linux** (Steam/Proton).
- The owner is comfortable writing and reviewing code, wants **lots of unit tests** ("minimal breakage as
  we iterate"), Python for the pipeline and busted for Lua tests, hosting on **GitHub** (private repo
  `muffins/levelpath`).
- Working style that worked: feature branch per milestone → PR → CI green on Ubuntu and Windows → the
  owner merges. The owner asked Claude to keep going milestone to milestone.

**Hard boundary (set at the start):** no automation of gameplay (movement, targeting, casting, looting),
no unlockers, memory reading or simulated input. The addon only shows information.

## 2. Where things live

| What | Where |
|---|---|
| Repo | GitHub `muffins/levelpath` (private). Linux clone: `/home/muffins/work/repos/levelpath` |
| Design doc | Claude Docs: "Leveling Route Addon — Design Doc", https://claude.ai/artifact/TAVHEvnCaCVQaVrK1Hv9VN |
| QuestieDB checkout | next to the repo, `../QuestieDB` (pinned commit in `questiedb.ref`) |
| Release | `v0.4.0-rc1` pre-release with `LevelPath-0.4.0.zip` (built by the `package` workflow) |
| Linux AddOns | `~/.local/share/Steam/steamapps/compatdata/3356947353/pfx/drive_c/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns` (0.4.0 deployed there) |
| Windows AddOns | `C:\Program Files\Blizzard\World of Warcraft\_forever_\Interface\AddOns` |

PRs: #1 milestone 3 (merged), #2 milestone 4 (merged), #3 Windows packaging + this handoff (open at the
time of writing).

## 3. What is built (milestones 1–4 of the design doc)

**Pipeline (Python, `pipeline/levelpath_pipeline/`)**: reads QuestieDB's merged Forever export, quest XP
support data and zone data, normalizes, validates (prerequisite cycles are errors; dangling references are
warnings), annotates (quest zone, NPC/object spawn centers, quest item sources), selects one faction and
emits a chunked, load-on-demand data pack `LevelPath_Data_Horde` (Meta, Quests, Npcs, Objects, Zones, Items).

Real Horde pack from QuestieDB `8c4574e`: 3962 quests, 3747 NPCs, 785 objects, 90 zones, 2198 items,
about 2.6 MB, 0 errors, ~1925 warnings (mostly: prerequisites pointing at non-Horde quests, NPCs without
spawns, ~930 quests whose collect items have no located source).

**Addon (`addon/LevelPath/`, interface 16001, version 0.5.1)**

| Layer | Modules |
|---|---|
| Core (pure) | Init, Util (64-bit-safe masks), Events (bus), Scheduler (coroutines, frame budget, debounce) |
| Profiles | Races, Registry (contracts), Class/_Base (parameterized) + Warrior (spec-aware), Faction/Horde, Version/Classic + Forever |
| Model (pure) | Context (PlayerContext), World (pack + geometry, indexes) |
| Planner (pure) | Eligibility, Geography, QuestEstimate, ZoneScorer, Route, Progress |
| Format (pure) | ZoneReport, StepFormat (title/instruction/short), ArrowMath, Panel (guide display model) |
| UI | StepFrame (draws a Panel model; minimize, strike-through, state colors) |
| Adapters | Store (schema + migrations), ContextReader, WowEvents, DataPack (validated, global cleared), Geometry |
| Integrations | TomTom (`LP.Waypoint`) |
| App | Runtime (refresh, context diff, data, zone planning), Guide (route + frame), Commands (`/lp`) |

Behavior in game: guide frame (quest title heading + plain instruction, a checklist for the current stop
with the current step yellow and finished steps struck through, "Then: ..." lines for later stops, advice,
status with XP/hour, arrow + distance, Skip/Replan, a minimize button); zone advice in chat once per change;
`/lp`, `/lp route`, `/lp skip`, `/lp replan`, `/lp show|hide|min`, `/lp zones`, `/lp dump [label]`,
`/lp dump clear`, `/lp spec arms|fury|prot|auto`. A new route is built at first login, after a level-up, when
finished, when advice points to a new zone, when the data pack changed, or on `/lp replan`; otherwise the
saved route is kept and progress is recomputed from the quest log (`QUEST_LOG_UPDATE`, 250 ms debounce).
Routes respect the quest log size (Classic 20), which forces turn-in checkpoints; steps are grouped into
stops (town = same giver within 60 yd, field = objectives within 250 yd, travel, grind).

**0.5.0 (pre-M5 feedback, branch `pre-m5-feedback`)**: the guide-style frame above, quest-log cap, stops,
`Format/` layer, App split (Runtime/Guide/Commands talking over the bus), progress-only refreshes that do not
re-score zones (`Context.Diff`), `QUEST_LOG_UPDATE`/`PLAYER_XP_UPDATE`/`PLAYER_ENTERING_WORLD` handling,
SavedVariables schema 2 (drops 0.4 routes), pack id on routes, data pack validation, faster `Route.Improve`
(distance matrix, in-place scoring), CI actions pinned by SHA with a write token only in the release job,
`--run-export` refusing an unpinned QuestieDB (`--allow-unpinned`), native-tools Windows setup.

**0.5.1 (feedback round 2, branch `guide-feedback-2`)**:
- Arrow and distance stay visible when the frame is minimized (small, on the title bar).
- Step text names places: "Accept the quest from X at Crossroads (52, 31)", "Kill Raptor in the Forgotten
  Pools (45, 38)", "... in central Stonetalon Mountains (40, 60)". `Format/Place.lua` (pure) words it from, in
  order: the game's explored-area name at the spot, the nearest town (`world.towns`, flight points read by
  `Adapters/Places.lua`), the part of the zone. Both client APIs (`C_TaxiMap.GetTaxiNodesForMap`,
  `C_MapExplorationInfo.GetExploredAreaIDsAtPosition`) are UNVERIFIED on Forever and fall back cleanly.
- Solo filter: dungeon, elite and far-too-high quests are no longer routed when they are already in the log
  (dungeon quests picked up in town were being routed); a finished one is still turned in. Quests given
  outside whose kill targets/objects are inside an instance count as dungeon quests; quest items count as
  elite-only when every source is elite. A chat line names the quests in the log that are left out.
- Pipeline: dungeon zones are named from `dungeons.lua` (were "Referenced dungeon area"), and
  "Sub-zone -> Zone" names keep the sub-zone (rebuild the pack to pick this up).
- Local testing without the native toolchain: the busted/luacheck suites also run under `lupa` (PyPI's
  bundled Lua 5.1) with small shims; that harness lives outside the repo.

**Tooling**: bootstrap, test runner (with `--watch`), deploy, package; CI (`ci.yml`, Ubuntu + Windows),
release packaging (`package.yml`).

**Tests at handoff**: 251 busted (1 pending on purpose: mob XP), 86 pytest (0.5.0 + M5 work: 358 busted incl. 30 real-pack scenarios, 91 pytest), luacheck and ruff clean,
green on Ubuntu and Windows CI.

## 4. Verified facts and their sources

| Fact | Source |
|---|---|
| Forever interface is `16001` | Questie `Questie_Forever.toc` (Questie commit `e91f9c36`) |
| Forever detection: `WOW_PROJECT_ID == WOW_PROJECT_CAMELOT` | Questie `Modules/VersionCheck.lua` |
| Quest XP: multiplier `2*(questLevel - playerLevel) + 20`, clamped to [floor, 10] tenths, then Questie's rounding bands; **Forever floor is 5 (50%)**, Classic floor is 1 (10%); 0 XP at max level | Questie `Database/QuestXP/QuestieXP.lua` |
| Race mask bits: race ID − 1 for classic races; Skyborne Alliance ID 95 → bit 32, Skyborne Horde ID 96 → bit 33; Forever all-Horde mask = 8589934770 | QuestieDB `src/corrections/enum/expansions.lua` |
| Prefer `C_QuestLog` APIs, fall back to Classic globals; Forever is on the modern engine but Retail availability does not prove Forever support | Questie `Modules/QuestieCompat.lua`, `docs/classic-api-availability.md` |
| Questie's data lives in the separate **QuestieDB** addon (`LibQuestieDB`), which has its own Forever dataset and corrections | Questie `docs/questiedb-integration.md`, QuestieDB `docs/forever.md` |
| `tools/export-forever.lua --include-authored` writes merged Forever tables as plain Lua (one entity per line, field names in a header) | QuestieDB `tools/export-forever.lua`, `tools/export/inline.lua` |
| Quest XP data: `support/Forever/QuestXP/xpDB-classic.lua` then `xpDB-traces.lua` (`{questLevel, xp}`) | QuestieDB `docs/forever.md` |
| Zone data: `support/Forever/Zones/` (area → UiMap with names in comments, sub-zone parents, dungeons) | QuestieDB files |
| Quest `specialFlags` bit value 2 = exploration or scripted event; QuestieDB lists the protected friendly NPC as the "creature" objective (e.g. quest 1090 "Gerenzo's Orders", Piznik) | cMaNGOS flag convention; seen in real data |
| Item drop sources: item fields `npcDrops`, `objectDrops`, `itemDrops` (containers) | QuestieDB `src/meta/itemMeta.lua` |

## 5. Still unverified (do not treat as facts)

- **Mob XP formula and gray levels** (`Profiles/Version/Classic.lua`): from community documentation; tests
  pin only the shape. To verify: record real kills (planned session report).
- **Time model**: kill seconds per class/spec, downtime, default objective counts (8 kills, 8 items at 2
  kills each), run speed 7 yd/s, event 120 s. All first guesses.
- **Built-in arrow direction**: assumes world x = north, y = west, and `GetPlayerFacing()` counter-clockwise
  from north; `Texture:SetRotation` counter-clockwise. TomTom is the safe choice until checked in game.
- **Step frame layout/fonts**: only tested with mocks.
- **Talent API layout on Forever**: both known `GetTalentTabInfo` layouts are handled; `/lp spec` overrides.
- **Has not run in the real game client yet.** First in-game test was about to happen at handoff.
- **Place-name APIs on Forever** (0.5.1): flight points per map and explored-area names; check that the step
  text shows towns ("at Crossroads") and area names in game.

## 6. Design decisions and why

- **Own addon, not Guidelime**: Guidelime only plays pre-written routes; re-planning needs our own planner.
- **Planner runs in game (Lua)**, not only offline: it must re-plan from the live character at login and
  after detours. The offline pipeline only builds data.
- **QuestieDB export instead of an in-game export addon**: same corrected data, no game client needed,
  no dependence on Questie internals.
- **One rule for every decision**: a task is worth doing only if its XP per minute beats what you would earn
  elsewhere, counting travel. Zone advice needs a **20% margin** to recommend moving (stops flip-flopping).
- **Gray quests are kept** on Forever (50% XP floor).
- **Progress is derived, not stored**: only skips are saved, so reloads/detours cannot desync the route.
- **Event quests** (flag 2 or friendly "kill" target) are timed as events, never as kills.
- Generated packs live in `build/` (git-ignored); releases rebuild them in CI from the pinned QuestieDB.
- Licensing: QuestieDB is GPL-3.0; the repo has no license file yet and releases are private. Decide before
  making anything public.

## 7. Gotchas met during the session

- hererocks needs `--no-readline` on this Linux box (bootstrap does that); on Windows it needs the Visual
  Studio Build Tools ("Desktop development with C++"); CI relies on the same vswhere lookup.
- `python -m levelpath_pipeline` needs the package installed (`pip install -e .`, done by bootstrap).
- On the Linux box an invalid `GITHUB_TOKEN` env var shadows the keyring login: use `env -u GITHUB_TOKEN gh`.
- Claude Code auto mode blocked (1) running code from a freshly downloaded repo and (2) pushing a release tag
  until the owner explicitly asked; expect permission prompts for similar actions.
- Busted fixtures must not share mutable tables across tests (a shared geometry table caused false failures).
- CI runs once per PR (push trigger limited to `main`).

## 8. What comes next

Milestones from the design doc, with what is already partly done:

1. **Milestone 5: re-planning.** Mostly done (branch `pre-m5-feedback`, after the 0.5.0 commits):
   - **Simulator** (`Planner/Simulator.lua`): walks a route predicting level/XP per step (kill XP at
     objectives, quest XP at turn-in computed at the level you will be then, grind to a level).
   - **Level legs** (`Route.LevelLeg`, `Route.Build`): after the first leg, quests that open at a predicted
     level are added behind a "Reach level N" gate step (`kind = GRIND, gate = true`, key `LEVEL:N`), which
     is already done (invisible) when the prediction holds. Gate = max(requiredLevel, questLevel - 3).
     Up to 2 extra legs of 6 quests. Routes now span several levels (`plan.untilLevel`).
   - **Drift**: routes save `start = {level, xp, xpMax}` and `expect[i]` (XP gained after step i). The guide
     re-plans when the character is more than half a level ahead of the prediction at the current step
     (`Guide.DRIFT_LEVELS`), never inside an instance (checked again on the loading screen out), or when
     past `untilLevel`. A level-up along the plan no longer throws the route away. Old routes without
     `expect` still re-plan on every level.
   - **XP per level**: `version.xpToNext` uses the Classic table (UNVERIFIED for Forever); the addon
     records the client's real `UnitXPMax` per level in `LevelPathDB.xpMax[version]` and prefers it.
   - **Golden scenarios**: `tests/lua/scenarios/real_pack_spec.lua` runs the whole planner on the real pack
     (levels 14-38, five zones) and checks rules: log cap, step order, accepts only at a predicted level
     that allows them, steady predictions, a panel. Pending when no pack is built (CI).
   Still to do: scenarios from real `/lp dump` contexts (no dumps saved yet: ask the owner to `/lp dump`
   at a few points), `GROUP_ROSTER_UPDATE` (drift already catches group XP), tuning `DRIFT_LEVELS` and the
   gate wording in game, and checking the recorded `xpMax` values against the Classic table.
   First in-game run happened (0.4.0, level 28 Ashenvale route saved; no errors reported).
2. **Milestone 6: tuning.** Session report (`/lp report`: actual vs. estimated XP/hour), record kills to verify
   mob XP, fit the time model; flight paths and hearthstone in routes; optional auto-accept/turn-in for
   planned quests (off by default, Shift to suppress).
3. **Milestone 7: prove the abstraction.** A caster class profile with no changes to `Planner/`; later an
   Alliance faction profile and pack.

Also on the list: verify the arrow in game, look at the first real in-game run with the owner, and consider
quest reward value (QuestieDB item `questRewards` + item class/subclass for weapons and shields).

## 9. Setting up on Windows

1. Install Git, Python 3.10+, and the Visual Studio Build Tools ("Desktop development with C++").
2. `git clone git@github.com:muffins/levelpath.git` and `git clone https://github.com/Questie/QuestieDB.git`
   side by side; `git -C QuestieDB checkout <sha from levelpath/questiedb.ref>`.
3. In `levelpath`: `python tools\bootstrap.py` (finds MSVC with vswhere; run it from a normal terminal, since
   Claude Code sets `NoDefaultCurrentDirectoryInExePath=1`, which breaks hererocks), then `python tools\test.py`.
   Shell: PowerShell 7 + native *nix tools from winget (busybox-w32, uutils, ripgrep, fd, jq, less, gh);
   Git Bash does not run on this box (mandatory ASLR). See CLAUDE.md.
4. Data pack: `.venv\Scripts\python -m levelpath_pipeline build --questiedb ..\QuestieDB --faction Horde --run-export`.
5. Install: `.venv\Scripts\python tools\deploy.py`, or just extract the release zip into AddOns.
