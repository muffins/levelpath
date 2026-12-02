local addon = require("helpers.addon")
local F = require("fixtures.barrens_world")

describe("Route", function()
  local LP, Route, world, profiles

  local function keys(steps)
    local list = {}
    for i, s in ipairs(steps) do list[i] = s.key end
    return list
  end

  local function position(steps, key)
    for i, s in ipairs(steps) do
      if s.key == key then return i end
    end
    return nil
  end

  before_each(function()
    LP = addon.load()
    Route = LP.Route
    world = F.world(LP)
    profiles = F.profiles(LP)
  end)

  describe("steps for one quest", function()
    it("needs accept, objective and turn-in when not started", function()
      local steps = Route.QuestSteps(F.context(LP), world, 202)
      assert.same({ "ACCEPT:202", "OBJECTIVE:202", "TURNIN:202" }, keys(steps))
      assert.same({ zone = 406, x = 40, y = 60 }, steps[1].point)
      assert.equal("npc", steps[1].targetKind)
      assert.equal(1101, steps[1].targetId)
      assert.same({ zone = 406, x = 35, y = 65 }, steps[2].point)
    end)

    it("skips accepting a quest in the log, and objectives once complete", function()
      local log = { [202] = { complete = false, objectives = {} } }
      assert.same({ "OBJECTIVE:202", "TURNIN:202" }, keys(Route.QuestSteps(F.context(LP, { questLog = log }), world, 202)))
      assert.same({ "TURNIN:104" }, keys(Route.QuestSteps(F.context(LP), world, 104)))
    end)

    it("has no objective step for a talk-only quest", function()
      assert.same({ "ACCEPT:401", "TURNIN:401" }, keys(Route.QuestSteps(F.context(LP), world, 401)))
    end)
  end)

  describe("rules", function()
    it("chains accept -> objective -> turn-in, and prerequisite turn-in -> follow-up accept", function()
      local ctx = F.context(LP)
      local steps = {}
      for _, id in ipairs({ 202, 206 }) do
        for _, s in ipairs(Route.QuestSteps(ctx, world, id)) do steps[#steps + 1] = s end
      end
      local preds = Route.Rules(ctx, world, steps)
      assert.same({ "ACCEPT:202" }, preds["OBJECTIVE:202"])
      assert.same({ "OBJECTIVE:202" }, preds["TURNIN:202"])
      assert.same({ "TURNIN:202" }, preds["ACCEPT:206"])
      assert.same({}, preds["ACCEPT:202"])
    end)

    it("ignores prerequisites that are already done or not in the route", function()
      local ctx = F.context(LP, { completed = { [202] = true } })
      local preds = Route.Rules(ctx, world, Route.QuestSteps(ctx, world, 206))
      assert.same({}, preds["ACCEPT:206"])
    end)

    it("refuses to order steps whose rules form a cycle", function()
      local a = { key = "A", kind = "ACCEPT", quest = 1 }
      local b = { key = "B", kind = "ACCEPT", quest = 2 }
      assert.has_error(function()
        Route.NearestNeighbor(world, nil, { a, b }, { A = { "B" }, B = { "A" } })
      end)
    end)
  end)

  describe("chain expansion", function()
    it("adds a follow-up unlocked by a chosen quest", function()
      local out = Route.ExpandChains(F.context(LP), world, profiles, 406, { 202, 201 }, 0)
      assert.same({ 202, 201, 206 }, out)
    end)

    it("does not add follow-ups worse than the minimum rate, or for unchosen prerequisites", function()
      assert.same({ 202 }, Route.ExpandChains(F.context(LP), world, profiles, 406, { 202 }, 1e9))
      assert.same({ 201 }, Route.ExpandChains(F.context(LP), world, profiles, 406, { 201 }, 0))
    end)
  end)

  describe("ordering", function()
    it("keeps every rule and visits every step once", function()
      local ctx = F.context(LP)
      local steps = Route.Order(ctx, world, { 202, 201, 203, 206 }, { zone = 406, x = 40, y = 60 })
      assert.equal(12, #steps) -- 4 quests x (accept, objective, turn in)
      for _, q in ipairs({ 201, 202, 203, 206 }) do
        assert.is_true(position(steps, "ACCEPT:" .. q) < position(steps, "OBJECTIVE:" .. q))
        assert.is_true(position(steps, "OBJECTIVE:" .. q) < position(steps, "TURNIN:" .. q))
      end
      assert.is_true(position(steps, "TURNIN:202") < position(steps, "ACCEPT:206"))
    end)

    it("picks up quests that share a giver together before heading out", function()
      local steps = Route.Order(F.context(LP), world, { 202, 201, 203 }, { zone = 406, x = 40, y = 60 })
      assert.same({ "ACCEPT:201", "ACCEPT:202", "ACCEPT:203" }, { steps[1].key, steps[2].key, steps[3].key })
    end)

    it("improvement never makes a route longer than nearest-neighbor", function()
      local ctx = F.context(LP)
      local start = { zone = 17, x = 52, y = 31 }
      local steps = {}
      for _, id in ipairs({ 101, 102, 103, 104 }) do
        for _, s in ipairs(Route.QuestSteps(ctx, world, id)) do steps[#steps + 1] = s end
      end
      local preds = Route.Rules(ctx, world, steps)
      local nn = Route.NearestNeighbor(world, start, steps, preds)
      local improved, cost = Route.Improve(world, start, nn, preds)
      assert.is_true(cost <= Route.Cost(world, start, nn) + 1e-9)
      assert.is_true(Route.IsValid(improved, preds))
    end)

    it("is deterministic", function()
      local a = Route.Order(F.context(LP), world, { 202, 201, 203, 206 }, { zone = 406, x = 40, y = 60 })
      local b = Route.Order(F.context(LP), world, { 206, 203, 201, 202 }, { zone = 406, x = 40, y = 60 })
      assert.same(keys(a), keys(b))
    end)
  end)

  describe("random worlds (property test, fixed seeds)", function()
    -- Small deterministic generator so failures reproduce exactly.
    local function rng(seed)
      local state = seed
      return function(n)
        state = (state * 1103515245 + 12345) % 2147483648
        return state % n + 1
      end
    end

    for seed = 1, 25 do
      it("seed " .. seed .. ": every rule holds and improvement never hurts", function()
        local rand = rng(seed)
        local pack = { zones = { [1] = { id = 1, uiMapId = 1 } }, npcs = {}, objects = {}, quests = {} }
        local n = 5 + rand(6)
        for q = 1, n do
          local giver, mob = 100 + q, 200 + q
          pack.npcs[giver] = { id = giver, friendlyTo = "H", center = { zone = 1, x = rand(99), y = rand(99) } }
          pack.npcs[mob] = { id = mob, minLevel = 10, maxLevel = 10, center = { zone = 1, x = rand(99), y = rand(99) } }
          local finisher = rand(3) == 1 and (100 + rand(n)) or giver
          pack.npcs[finisher] = pack.npcs[finisher] or { id = finisher, center = { zone = 1, x = rand(99), y = rand(99) } }
          local pre = (q > 1 and rand(3) == 1) and { rand(q - 1) } or nil
          pack.quests[q] = { id = q, zoneId = 1, questLevel = 10, baseXp = 500, startNpcs = { giver },
                             endNpcs = { finisher }, killNpcs = { mob }, preQuestSingle = pre }
        end
        local w = LP.World.New(pack, { [1] = { continent = 1, ox = 0, oy = 0, ux = 1000, uy = 0, vx = 0, vy = 1000 } })
        local ctx = F.context(LP, { questLog = {}, completed = {} })
        local ids = {}
        for q = 1, n do ids[q] = q end
        local start = { zone = 1, x = rand(99), y = rand(99) }
        local steps = {}
        for _, id in ipairs(ids) do
          for _, s in ipairs(Route.QuestSteps(ctx, w, id)) do steps[#steps + 1] = s end
        end
        local preds = Route.Rules(ctx, w, steps)
        local nn = Route.NearestNeighbor(w, start, steps, preds)
        local best, cost = Route.Improve(w, start, nn, preds)
        assert.is_true(Route.IsValid(best, preds))
        assert.equal(#steps, #best)
        local seen = {}
        for _, s in ipairs(best) do
          assert.is_nil(seen[s.key], "step visited twice: " .. s.key)
          seen[s.key] = true
        end
        assert.is_true(cost <= Route.Cost(w, start, nn) + 1e-9)
      end)
    end
  end)

  describe("full plan", function()
    local function plan(ctxOverrides, input)
      local ctx = F.context(LP, ctxOverrides)
      local base = {
        currentZone = 17, targetZone = 406, quests = { 202, 201, 203 }, finishFirst = { 104 },
        start = { zone = 17, x = 52, y = 31 }, grindRate = 3.9, grindPoint = { zone = 406, x = 35, y = 65 },
        hub = { zone = 406, x = 40, y = 60 },
      }
      for k, v in pairs(input or {}) do base[k] = v end
      return Route.Build(ctx, world, profiles, base)
    end

    it("finishes first, travels, does the zone, then grinds", function()
      local p = plan()
      local k = keys(p.steps)
      assert.equal("TURNIN:104", k[1])
      assert.equal("GOTO:406", k[2])
      assert.equal("GRIND:27", k[#k])
      assert.is_not_nil(position(p.steps, "ACCEPT:206")) -- chain follow-up added
      assert.is_true(position(p.steps, "TURNIN:202") < position(p.steps, "ACCEPT:206"))
      assert.equal(406, p.zone)
      assert.equal(26, p.level)
      assert.is_true(p.walkingSeconds > 0)
    end)

    it("has no travel step when staying in the current zone", function()
      local p = plan({ mapId = 1442, x = 40, y = 60, questLog = {} },
        { currentZone = 406, finishFirst = {}, start = { zone = 406, x = 40, y = 60 } })
      assert.is_nil(position(p.steps, "GOTO:406"))
      assert.equal("ACCEPT", p.steps[1].kind)
    end)

    it("has no grind step when grinding is not worth it", function()
      local p = plan(nil, { grindRate = 0 })
      assert.is_nil(position(p.steps, "GRIND:27"))
    end)
  end)
end)
