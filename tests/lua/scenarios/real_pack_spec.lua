-- Golden scenarios: the whole planner (zone ranking -> route -> simulator -> guide panel) on the real
-- Horde data pack, for characters at several levels. These check rules that must hold on real data,
-- not exact routes (those change with every QuestieDB update).
--
-- Needs a built pack (python -m levelpath_pipeline build ...); pending when there is none, as in CI.
local addon = require("helpers.addon")
local F = require("fixtures.barrens_world")

local PACK_DIR = "build/addon/LevelPath_Data_Horde/"
local LOG_CAP = 20

local function loadPack()
  local toc = io.open(PACK_DIR .. "LevelPath_Data_Horde.toc", "r")
  if not toc then
    return nil
  end
  toc:close()
  local saved = rawget(_G, "LevelPathData")
  for _, file in ipairs(addon.tocFiles(PACK_DIR .. "LevelPath_Data_Horde.toc")) do
    dofile(PACK_DIR .. file)
  end
  local pack = rawget(_G, "LevelPathData").Horde
  rawset(_G, "LevelPathData", saved)
  return pack
end

-- A played character: quests far below the level are done (so the log of the past is realistic).
local SCENARIOS = {
  { name = "level 14 in the Barrens", level = 14, zone = "The Barrens", x = 52, y = 31 },
  { name = "level 22 in Stonetalon", level = 22, zone = "Stonetalon Mountains", x = 47, y = 61 },
  { name = "level 28 in Ashenvale (the owner's character)", level = 28, zone = "Ashenvale", x = 73, y = 61 },
  { name = "level 33 in Thousand Needles", level = 33, zone = "Thousand Needles", x = 45, y = 50 },
  { name = "level 38 in Stranglethorn", level = 38, zone = "Stranglethorn Vale", x = 32, y = 28 },
}

describe("real data pack scenarios", function()
  local pack = loadPack()
  if not pack then
    pending("no data pack in " .. PACK_DIR .. " (build one to run these)")
    return
  end

  local LP = addon.load()
  local world = LP.World.New(pack, {})
  local profiles = F.profiles(LP)
  local zoneByName = {}
  for id, z in pairs(pack.zones) do
    if z.name then
      zoneByName[z.name] = id
    end
  end

  for _, sc in ipairs(SCENARIOS) do
    describe(sc.name, function()
      local zone = zoneByName[sc.zone]
      local ctx, plan, ranking, sim

      setup(function()
        assert.is_number(zone, "zone " .. sc.zone .. " is in the pack")
        local completed = {}
        for _, id in ipairs(world.questIds) do
          local q = world.quests[id]
          if (q.questLevel or 0) > 0 and q.questLevel < sc.level - 6 then
            completed[id] = true
          end
        end
        local xpMax = profiles.version.xpToNext(sc.level)
        ctx = F.context(LP, { level = sc.level, xp = math.floor(xpMax / 3), xpMax = xpMax, questLog = {},
                              completed = completed, mapId = pack.zones[zone].uiMapId, x = sc.x, y = sc.y })
        local zones
        ranking, zones = LP.ZoneScorer.Rank(ctx, world, profiles, {})
        local advice = LP.ZoneScorer.Advise(ranking, zones, zone)
        local target, score = LP.Guide.Target({ ranking = ranking, advice = advice, currentZone = zone })
        local started = os.clock()
        plan = LP.Route.Build(ctx, world, profiles, {
          currentZone = zone, targetZone = target, quests = score.quests,
          finishFirst = advice and advice.action == "move" and advice.finishFirst or {},
          start = LP.ZoneScorer.PlayerPoint(ctx, world), grindRate = score.grindRate,
          grindPoint = score.grindPoint, hub = score.hub, logCap = LOG_CAP,
        })
        plan.buildSeconds = os.clock() - started
        plan.skipped = {}
        sim = LP.Simulator.Walk(ctx, world, profiles, plan.steps)
      end)

      it("ranks zones and builds a well-formed route quickly", function()
        assert.is_true(#ranking > 0)
        assert.is_true(#plan.steps > 0)
        assert.is_true((LP.Route.IsWellFormed(plan)))
        assert.is_true(plan.buildSeconds < 1, "route took " .. plan.buildSeconds .. " s")
      end)

      it("never holds more quests than the log allows", function()
        assert.equal(0, LP.Route.CapViolations(plan.steps, LOG_CAP, 0))
      end)

      it("keeps every quest's steps in order: accept, objectives, turn in", function()
        local seen = {}
        local rank = { ACCEPT = 1, OBJECTIVE = 2, TURNIN = 3 }
        for _, s in ipairs(plan.steps) do
          if s.quest then
            assert.is_true((seen[s.quest] or 0) < rank[s.kind], "quest " .. s.quest .. " out of order")
            seen[s.quest] = rank[s.kind]
          end
        end
      end)

      it("only sends you to accept quests you will have the level for", function()
        local level = ctx.level
        for i, s in ipairs(plan.steps) do
          if s.kind == "ACCEPT" then
            local need = world.quests[s.quest].requiredLevel or 0
            assert.is_true(need <= level, ("step %d %s needs level %d, predicted %d"):format(i, s.key, need, level))
          end
          level = sim.after[i].level
          if s.kind == "GRIND" then
            level = math.max(level, s.untilLevel)
          end
        end
      end)

      it("predicts steady progress and plans at least one level", function()
        for i = 2, #plan.expect do
          assert.is_true(plan.expect[i] >= plan.expect[i - 1])
        end
        assert.is_true(plan.untilLevel > ctx.level)
      end)

      it("draws a guide panel for the first step", function()
        local model = LP.Panel.Build(plan, ctx, world)
        assert.is_false(model.finished)
        assert.is_true(#model.heading > 0)
        assert.is_true(#model.instruction > 0)
      end)
    end)
  end
end)
