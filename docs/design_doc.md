# Leveling Route Addon — Design Doc

Dec 1, 2026 · @Nick

## Summary and goals

We will build a free, self-written leveling addon for WoW Forever, a Classic server that stays close to the original game with a few changes. It plans the route with the most XP per hour from public quest data, re-plans whenever you log in or level up, and tells you when it's time to leave a weak zone. Version 1 targets a solo Horde warrior. Class, faction and game-data specifics live in pluggable profiles and data packs, so adding a caster or Alliance support means adding a module, not rewriting the core.

**Goals**

- **XP per hour comes first.** Every recommendation (next quest, next zone, "leave this zone now") is ranked by estimated XP per minute of play.
- **Re-plan from where you really are.** At login, at level-up, and when the quest log changes unexpectedly (a dungeon, group play, a detour), rebuild the plan from your real level, XP and completed quests.
- **Zone advice.** When the current zone's remaining XP falls well below a reachable alternative, recommend leaving, along with the few turn-ins worth finishing first.
- **Modular and abstract.** Class, faction, race and game-version knowledge sit behind narrow interfaces; the planning core knows nothing about warriors or the Horde.
- **Built from public data.** An offline pipeline collects and normalizes quest, NPC and map data into compact data packs that ship with the addon.
- **Works on Windows and Linux.** The addon is pure in-game Lua (identical on both); the pipeline and dev tools are Python and run on both.
- **Free,** and small enough for one person to maintain.

**Non-goals for version 1**

- Any automation of movement, targeting, combat or looting. Every action in the game stays a click or keypress you make.
- Group play and shared quests (the design leaves room for them; see the Profiles section).
- Classes other than warrior and factions other than Horde. The interfaces exist, but only the warrior and Horde implementations are written.
- Talent, gear or profession advice.

## Background: why build our own

Existing guides play routes that someone wrote in advance. None of them re-plan from your actual state or compare zones by XP per hour, and that's the core of what we want.

| Tool | Cost | What it does | Why it isn't enough |
| --- | --- | --- | --- |
| Questie (installed) | Free, GPL-3.0 | Quest givers, objectives and turn-ins on the map | No ordering, no zone advice |
| RestedXP / Zygor | Paid subscription | Hand-built step-by-step routes, an arrow, auto-advancing steps | Costs money; fixed routes; break when you go off-route |
| Guidelime | Free, open source | Plays community-written guides | Same fixed-route problem; can't re-plan |

Questie stays useful alongside us: it keeps drawing objectives on the map, and we add the decision of what to do next.

Approximate, from memory: these descriptions haven't been checked against each project's current release.

## Rules: what's allowed and what isn't

The client blocks addons from "protected" functions: movement, targeting, casting and using items need a real keypress or click. We design within those limits and never try to get around them. WoW Forever handles addons exactly as standard WoW does, so the standard addon rules, limits and install location apply.

| Feature | Allowed? | Notes |
| --- | --- | --- |
| Show the next step, a waypoint arrow, map pins, zone advice | Yes | Pure display |
| Re-plan from the character's state and quest log | Yes | Reads information the client exposes to every addon |
| Auto-advance on quest events | Yes | Reacts to events the client fires |
| Auto-accept and auto-turn-in when you open a quest dialog | Yes | Optional; you still walk up and click the NPC |
| A button that targets the next mob | Only with a keypress you make | A secure button you click is fine; firing it automatically is not |
| Movement, auto-attack, rotations, looting | No | Protected; would need an unlocker or outside tool |
| Reading game memory, screen-scraping, simulated input | No | Outside the addon system; not part of this project |

**Design rule:** every action in the game starts with your own click or keypress. The addon only decides what's worth doing next.

## Requirements

The must-haves are in-game re-planning from the character's real state, zone advice ranked by XP per hour, and a core that no class or faction is hard-coded into.

| ID | Requirement | Priority |
| --- | --- | --- |
| R1 | Plan from the live character: level, XP, rested XP, quest log, completed quests, location, known flight paths | Must |
| R2 | Re-plan at login, level-up and unexpected quest-log changes, and on demand with `/lp replan` | Must |
| R3 | Rank zones by estimated XP per hour for the current level, including travel cost; recommend leaving when another zone is clearly better | Must |
| R4 | Within a zone: choose quests and order accept, objective and turn-in steps to cut travel, respecting prerequisites, chains, exclusive quests, level and class/race limits | Must |
| R5 | Show the current step and the next 2–3, advancing on quest events; waypoint arrow | Must |
| R6 | Class, faction and race are pluggable profiles; the planning core has no warrior or Horde code | Must |
| R7 | Game data comes from data packs built offline from public sources; one pack per game version and faction | Must |
| R8 | Warrior profile (kill speed, downtime, weapon-upgrade weighting, class quests) and Horde profile | Must |
| R9 | Same addon on Windows and Linux; the pipeline and dev tools run on both | Must |
| R10 | Flight paths and hearthstone in routes, including where to set the hearthstone | Should |
| R11 | Session report: actual vs. estimated XP per hour, to tune the time model | Should |
| R12 | Group play and shared quests | Later (extension point only) |

**Non-functional:** a re-plan finishes within a few seconds and never freezes the game (work spread over frames); no per-frame cost except the arrow; loaded data for one faction stays within a few MB (to measure); the planner core runs outside the game for tests.

## Architecture

An offline pipeline turns public data into data packs. In the game, the addon reads your character, plans with the planning core plus the active class and faction profiles, and re-plans when reality drifts from the plan. Working name: **LevelPath** (`/lp`).

&#91;embedded content: architecture · offline generator feeding an in-game loop\]

The planning core is plain Lua with no WoW API calls. It takes a context table and returns a plan, so the same code runs in the game and in a test runner on your PC. Everything that touches the game sits in a thin adapter layer.

| Module | Job | Knows about WoW API? | Knows about class/faction? |
| --- | --- | --- | --- |
| Core (events, scheduler, saved state) | Event bus; spreads work over frames with coroutines; per-character saved state | Yes | No |
| Context reader | Builds a `PlayerContext` (level, XP, rested, quest log, completed quests, position, flight paths) | Yes | No |
| Planner: zone scorer | Ranks zones by XP per hour; decides when to recommend leaving | No | Only through profiles |
| Planner: selector + sequencer | Chooses quests and orders steps within a zone | No | Only through profiles |
| Planner: simulator | Walks the plan forward, tracking level and XP, to check it holds up | No | Only through profiles |
| Profiles | Class, faction and race behavior behind fixed interfaces | No | Yes: the only place |
| Data packs | Generated quest, NPC, zone and travel data per game version and faction | No | Data only |
| UI | Step frame, arrow, zone advice panel | Yes | No |
| Integrations | Optional Questie and TomTom hooks | Yes | No |

## Profiles: how classes, factions and versions plug in

Everything that differs between a warrior and a mage, or between Horde and Alliance, goes through four small interfaces. Adding a class means writing one profile file and listing it in the addon's `.toc`; the planner doesn't change.

| Profile | Chosen by | Answers | Version 1 |
| --- | --- | --- | --- |
| Class | `UnitClass` at login | How fast do I kill this mob? How much downtime per kill? How many mobs can I pull safely? Can I solo this quest? What's this reward worth to me? Which class quests must I do? | Warrior, spec-aware (Protection first); a `_Base` profile with generic defaults |
| Faction | `UnitFactionGroup` | Which quests, NPCs, flight paths and towns are mine? | Horde; mostly answered by the data pack's faction flags |
| Race | `UnitRace` | Starting zone; any racial modifiers | Horde races |
| Game version | Client build and the data pack's header | XP formulas, gray-level rules, max level, run speed | Classic (1.x) rules, adjusted for WoW Forever's changes |

The class interface, as a sketch (not final):

```lua
-- Profiles/Class/_Interface.lua: every function receives the PlayerContext
local ClassProfile = {
  id = "WARRIOR",
  killSeconds     = function(ctx, mob) end,     -- average time to kill one mob
  downtimeSeconds = function(ctx, kills) end,   -- eating or drinking between pulls
  maxSafePull     = function(ctx, mobLevel) end,-- mobs at once without dying
  canSolo         = function(ctx, quest) end,   -- elites, escorts, special mechanics
  rewardValue     = function(ctx, item) end,    -- item reward converted to minutes saved
  classQuests     = {},                         -- quest IDs to always include
}
LevelPath.Profiles.RegisterClass(ClassProfile)
```

Why this split works for casters later: a mage differs mostly in kill speed, safe pull size and drinking downtime, all of which are profile answers. Group play fits the same way later: a group modifier wraps the class profile (faster kills, shared quests) without touching the planner.

## Data pipeline: public quest data to data packs

A Python pipeline collects quest data, merges it into one schema, checks it and writes Lua data packs. **Questie is the main source,** because it already includes WoW Forever's changes. Other sources only fill fields Questie lacks, and Questie wins every conflict.

| Source | What it gives us | How we get it | Priority |
| --- | --- | --- | --- |
| Questie, as installed in your AddOns folder | Quests, givers, turn-ins, objectives, prerequisites, NPC levels and spawn coordinates, with WoW Forever's changes applied | **Milestone 0 result:** Questie's data lives in the separate QuestieDB addon, which has its own Forever dataset. Its exporter (`tools/export-forever.lua --include-authored`) writes the fully merged Forever tables as plain Lua, and the pipeline parses those offline. No in-game export addon is needed. | 1 |
| Open-source Classic server databases (vMaNGOS or cMaNGOS Classic) | Fields Questie doesn't keep, such as reward XP or mob details, for the original 1.x game | Bulk SQL dump from their public repositories | 2, gaps only |
| Public quest websites | Drop rates and other remaining gaps | Only where the site's terms allow; cached, rate-limited, generic client name | 3, only if needed |
| Our overrides file | Manual fixes found while playing | Hand-edited YAML in the repo | Always applied last |

Why this works well: the export already folds in QuestieDB's Forever corrections, and each file names its own fields in a header, so a schema change upstream fails loudly instead of shifting columns. Quest XP comes from QuestieDB's support data (`support/Forever/QuestXP`). The pack records the QuestieDB commit it was built from.

**Pipeline stages**

1. **Fetch**: read the Questie export (or Questie's files) and any fallback sources into a cache folder, recording the Questie version and date.
2. **Parse** with one adapter per source, so a new source is one new adapter.
3. **Normalize** into one schema: Quest, NPC, Object, Spawn, Zone, FlightNode.
4. **Merge** by source priority, then apply overrides.
5. **Validate**: quests with no turn-in NPC, impossible prerequisite cycles, objectives with no spawn location. The pipeline fails loudly rather than shipping bad data.
6. **Derive** what the planner needs precomputed: base quest XP, mob XP and density per zone and level band, the travel graph (zone links, flight paths, distances in yards).
7. **Emit** one load-on-demand data addon per game version and faction (for example `LevelPath_Data_Horde`), so only your faction's data is loaded.

## Core data model

The planning core sees two things: a `PlayerContext` snapshot going in, and a `Plan` coming out. Both are plain tables, which is what makes the core testable outside the game.

```lua
-- In: built by the context reader at login, level-up, or replan
PlayerContext = {
  version = "<game version id>", faction = "Horde", race = "Tauren", class = "WARRIOR", spec = "PROTECTION",
  level = 26, xp = 8120, xpMax = 19800, rested = 4000,
  zone = 1413, x = 51.2, y = 30.4,
  questLog = { [881] = { objectives = { { done = 3, need = 8 } } } },
  completed = { [840] = true, [867] = true },
  flightPaths = { [25] = true }, hearth = "Crossroads",
}

-- Out: the planner's recommendation
Plan = {
  zoneAdvice = { current = 1413, best = 1441, gainPct = 34, finishFirst = { 881 } },
  estXpPerHour = 41000,
  steps = {
    { t = "TURNIN",    q = 881, npc = 3338, zone = 1413, x = 51.5, y = 30.8 },
    { t = "FLY",       to = 25 },
    { t = "ACCEPT",    q = 1061, npc = 4049, zone = 1441, x = 46.0, y = 51.0 },
    { t = "OBJECTIVE", q = 1061, obj = 1, zone = 1441, area = { 40, 55, 46, 62 } },
  },
}
```

All IDs, coordinates and XP numbers above are placeholders, not checked values.

| Step type | Done when |
| --- | --- |
| ACCEPT | The quest appears in the quest log |
| OBJECTIVE | The objective counter is complete |
| TURNIN | The quest leaves the log as completed |
| GOTO | You come within a set radius |
| FLY / HEARTH / SETHEARTH | The zone changes, or the hearthstone location is set |
| GRIND | Level or XP reaches the target |
| TRAIN | Checked off by hand |

## Planning engine

One rule drives every decision: do a task only if its XP per minute beats what you'd earn elsewhere, counting the cost of getting there. Zone advice, quest choice and "finish these first" all come from that rule.

**1. Zone scoring and when to leave**

- For each candidate zone, estimate XP per hour over a short horizon (about the next hour of play): available quests you qualify for and that aren't gray, plus grinding as a fallback. Time = travel inside the zone + kills from the class profile + downtime.
- Subtract the travel time to get there (walking, flight paths, hearthstone) spread over that horizon.
- **Recommend leaving** when the best other zone beats the current one by more than a margin (20% to start, tunable). The margin stops the advice flipping back and forth.
- **Finish first:** before leaving, keep only the current-zone tasks whose own XP per minute beats the new zone's rate. Typically that's a turn-in on the way out, not a long kill quest.

**2. Quest selection and ordering in a zone**

- Each quest becomes accept, objective and turn-in nodes with map positions and estimated time. Constraints: accept before objectives before turn-in; prerequisites first; level requirements met.
- Greedy pick by XP per minute, then nearest-neighbor ordering, then 2-opt and swap passes that reject any move that breaks a constraint. Pick up everything in a town before leaving it; complete overlapping objectives together.

**3. Simulation across levels**

- Walk the plan forward, updating level and XP. At each simulated level-up, quests unlock or turn gray, so zone scoring re-runs. That gives a plan a few levels deep, not just the current zone.

**4. Re-planning (the "gone rogue" case)**

| Trigger | What happens |
| --- | --- |
| Login | Compare saved plan snapshot with live state; re-plan if level, completed quests or quest log differ |
| Level-up | Re-score zones; re-plan if advice changes |
| Quest done outside the plan, or XP from a dungeon or group | Mark drift; re-plan when you leave the instance or the group |
| `/lp replan` | Re-plan now |

Re-plans are debounced and run as a coroutine with a per-frame time budget, so the game never stutters.

**XP and time model.** XP formulas live in the game-version profile. Classic-era rules as I remember them (to verify on WoW Forever): mob XP rises with mob level, rested XP doubles kill XP, and quests well below your level give reduced XP: down to 10% on Classic, but never below 50% on Forever (confirmed in Questie's code), so gray quests stay worth scoring rather than dropping. Time estimates start as guesses (run speed about 7 yards/second; kill time from the class profile) and are tuned with your real session logs (R11).

**Warrior profile, version 1**

- **Spec-aware:** the profile reads your spec from where your talent points are, so the same warrior file handles Protection now and Arms or Fury later.
- **Protection (your Tauren, level 26):** slower kills but more survivability, so a larger safe pull size and less downtime than Arms. One-hand weapons and shields count as upgrades.
- Weigh weapon and shield rewards heavily; warriors depend on gear.
- Always include class quests (the Berserker Stance quest around 30 is next for you).
- Penalize elites and quests that need ranged pulls.

## In-game experience

One small movable frame shows the next steps and a zone-advice line; an arrow points to the next place. You shouldn't need to touch it while playing.

- **Step frame:** the current step in bold, the next 2–3 greyed out, and a status line ("Level 23 · est. 41k XP/hour · on pace"). Buttons: skip, back, re-plan.
- **Zone advice:** a banner when leaving is recommended, for example "The Barrens is 34% slower than Stonetalon now. Turn in 2 quests at Crossroads, then fly." You can dismiss it or say "stay here" for this session.
- **Re-plan notice:** after a login or level-up re-plan, a one-line message saying what changed ("Plan updated: you're level 25; skipping 4 quests now gray").
- **Waypoint arrow:** uses TomTom if installed, otherwise a basic built-in arrow. Open world only, because the client hides your position inside instances.
- **Quest dialogs:** optional auto-accept and auto-turn-in, only for quests in the plan. Holding Shift turns it off for that dialog.
- **Questie integration:** Questie keeps drawing objectives; we highlight the current target only.
- **Slash commands:** `/lp` (show or hide), `/lp replan`, `/lp zones` (ranked zone table with XP/hour), `/lp report` (session XP/hour, actual vs. estimated).

## Cross-platform setup and repo layout

The addon is cross-platform by nature: the WoW client runs the same Lua on Windows and on Linux (under Wine or Lutris). The only platform-specific part is where the AddOns folder lives, and a small deploy script handles that.

```text
levelpath/
  addon/
    LevelPath/                 # the addon you install
      LevelPath.toc
      Core/                    # events, scheduler (coroutines), saved state
      Adapters/                # the only code that calls the WoW API: context reader, UI glue
      Planner/                 # pure Lua: ZoneScorer, Selector, Sequencer, Simulator
      Profiles/
        Class/                 # _Interface.lua, _Base.lua, Warrior.lua
        Faction/               # Horde.lua (Alliance.lua later)
        Race/
        Version/               # XP rules: Classic.lua, Forever.lua
      UI/                      # StepFrame, Arrow, ZoneAdvice
      Integrations/            # Questie.lua, TomTom.lua (optional)
    LevelPath_Data_Horde/      # generated, load-on-demand data pack
    (generated packs are written to build/addon/, which is git-ignored)
  pipeline/                    # Python: sources/, normalize, validate, derive, emit
    overrides/                 # hand-written data fixes (YAML)
  tests/
    lua/
      unit/                    # one spec file per module
      contract/                # every registered profile must pass these
      scenarios/               # golden tests from saved PlayerContexts
      mocks/                   # fake WoW API: UnitLevel, quest log, talents, clock
      fixtures/                # tiny hand-made worlds: zones, quests, NPCs
    python/                    # pytest, with small fixture files
  tools/
    deploy.py                  # copy the addon into the AddOns folder
    test.py                    # runs busted + pytest on Windows or Linux
```

**Finding the AddOns folder.** `tools/deploy.py` and the pipeline (which reads Questie from the same folder) use one shared lookup, first match wins:

1. The `--addons-dir` command-line flag.
2. The `LEVELPATH_ADDONS_DIR` environment variable.
3. The default for the operating system:

| OS | Default AddOns folder |
| --- | --- |
| Windows | `C:\Program Files\Blizzard\World of Warcraft\_forever_\Interface\AddOns` |
| Linux (Steam, Proton) | `~/.local/share/Steam/steamapps/compatdata/3356947353/pfx/drive_c/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns` |

The script stops with a clear error if the folder doesn't exist, only ever writes `LevelPath*` folders, and has a `--dry-run` mode that lists what it would copy.

- **Capture real contexts:** `/lp dump` saves your live context to SavedVariables, so a real "gone rogue" situation becomes a test case on your PC.
- **Lint:** luacheck with the WoW globals declared; ruff for Python.
- **Optional CI:** a GitHub Actions run on Windows and Ubuntu if the repo goes on GitHub.

## Testing strategy

Tests come before or with every module, because we'll iterate a lot. Each change must leave `python tools/test.py` green on both Windows and Linux. The pure-Lua planner is what makes this cheap: almost everything runs outside the game in milliseconds.

**Principles**

- **Test first for the planner and profiles:** write the busted spec, watch it fail, then write the code.
- **Small hand-made worlds:** fixtures with 2–3 zones and a dozen quests, so every expected answer can be checked by hand. Real data is only used in scenario tests.
- **Deterministic:** no randomness without a fixed seed; the same context always produces the same plan.
- **Contract tests for extensibility:** one shared suite runs against every registered profile, so a new class or faction is tested the moment it's registered.
- **Golden scenarios:** real `/lp dump` contexts plus the expected plan; a change in the plan shows up as a readable diff, which you accept or reject.

**Lua suites (busted)**

| Suite | Example cases |
| --- | --- |
| Version rules (Classic, Forever) | Mob XP at equal level; gray-level cutoffs by player level; quest XP reduced when far below your level; rested XP doubles kill XP. Expected values come from verified sources; any unverified ones stay marked pending |
| Context reader (with mocks) | Builds a correct context from mocked level, XP, rested, quest log; detects Protection from talent points; handles an empty quest log and a full one |
| Profile contract (every profile) | Every function returns a number in a sane range for a base context; no errors on an unknown mob or quest; registration rejects a profile missing a function |
| Warrior profile | Protection kills slower than Arms on the same mob; Protection's safe pull size is at least Arms'; a shield reward is worth more to Protection than to Arms |
| Zone scorer | In a two-zone fixture the richer zone wins; a 19% better zone doesn't trigger advice, 21% does (20% margin); travel cost can flip the choice; "finish first" keeps only tasks above the new zone's rate |
| Selector and sequencer | Accept before objective before turn-in, always; prerequisites honored; gray and too-high quests excluded; exclusive quests never both chosen; 2-opt never makes the route longer; random quest graphs with fixed seeds never break a constraint |
| Simulator | XP adds up exactly; level-ups unlock the right quests; quests turn gray at the right level |
| Re-plan triggers | No change: no re-plan; level changed, or a quest completed outside the plan: re-plan; several events in a burst produce one re-plan |
| Scheduler | With a mocked clock, each slice of work stays within the frame budget; the plan finishes and the callback fires once |
| Architecture guard | Files in Planner/ never mention class, faction or race names, and never call WoW API functions (static scan) |
| Scenarios | "Tauren Protection warrior, level 26" context produces the stored plan; more contexts added as you capture them |

**Python suites (pytest)**

| Suite | Example cases |
| --- | --- |
| Questie export reader | Reads a small exported SavedVariables fixture; fails clearly on an unknown export version |
| Normalize and merge | Output matches the schema; Questie wins conflicts; gap sources only fill empty fields; overrides apply last |
| Validate | Each failure kind is caught: no turn-in NPC, prerequisite cycle, objective with no spawn |
| Emit | Generated Lua loads in Lua 5.1 and round-trips to the same data |
| AddOns folder lookup | Flag beats environment variable beats OS default; Windows and Linux defaults are correct; missing folder is an error; dry run writes nothing; never touches non-LevelPath folders |

**Running them:** `python tools/test.py` runs luacheck, busted and pytest in one go; `--watch` reruns on save. A git pre-commit hook can run the fast suites.

## Milestones

Zone advice (milestone 3) is the first payoff: it tells you where to level before any step-by-step routing exists. Each milestone ends with a check you can see in the game or in tests.

0. **Check Questie on WoW Forever.** Look at how your installed Questie stores WoW Forever's data, and find the functions the export addon can call.
   - Done when: we know whether the in-game export or file parsing is the main path.
1. **Skeleton and test harness.** Repo layout, `tools/deploy.py` with the AddOns lookup, `tools/test.py`, mocks, profile contract suite, architecture guard, an empty addon that loads on Windows and Linux.
   - Done when: `/lp` prints your `PlayerContext` (Tauren, Warrior, Protection, 26) in game on both machines, and all tests pass on both.
2. **Pipeline v1.** Questie export reader, normalize, validate, emit; Horde data pack for levels 20–40 first, since you're 26.
   - Done when: validation passes and a spot check of 20 Barrens and Stonetalon quests matches the game.
3. **Zone advice.** Zone scorer, warrior (Protection) and Horde profiles, `/lp zones`, the leave-zone banner.
   - Done when: the advice agrees with your sense of where to go, and you can't find an obviously better zone.
4. **Routing.** Selector, sequencer, step frame, arrow, auto-advance.
   - Done when: you play a full zone with no impossible step.
5. **Re-planning.** Simulator, login and level-up triggers, drift detection.
   - Done when: after a dungeon run or group session, logging in gives a sensible new plan.
6. **Tuning and range.** Session report, time-model fitting, data pack from level 1 to 60.
7. **Prove the abstraction.** A second class profile (a caster) with no changes to Planner/.
   - Done when: the diff touches only Profiles/, tests and the .toc, and the contract suite passes for it.

## Risks and open questions

**Risks**

| Risk | Effect | Mitigation |
| --- | --- | --- |
| WoW Forever's quests or XP rates differ from public data | Wrong XP estimates, missing or extra quests | Version profile holds XP rates; overrides file; session report shows the gap |
| Planning in Lua is too slow in the game | Stutter at login or level-up | Coroutine with a per-frame budget; precompute heavy parts in the pipeline; limit the horizon |
| Data packs use too much memory | Slower loading, addon memory warnings | Per-faction load-on-demand packs; drop fields the planner doesn't use |
| The time model is badly off | Advice looks right on paper but isn't fastest | Session report and fitting (milestone 6); 20% margin before advising a move |
| Profiles leak into the core over time | Adding a class gets expensive | Milestone 7 as a test; a lint rule that Planner/ never mentions class or faction names |
| Questie's internals or other source formats change | Pipeline breaks | One adapter per source; pin source versions; fail loudly |

**Open questions**

- [ ] Answered: Forever data comes from the QuestieDB addon's own Forever dataset, read offline through its exporter.
- [ ] Answered: hosted on GitHub; CI runs the tests on Windows and Ubuntu.
