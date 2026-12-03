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

  describe("quest log cap (turn-in checkpoints)", function()
    local function heldAlong(steps, held)
      local peak = held
      for _, s in ipairs(steps) do
        if s.kind == "ACCEPT" then held = held + 1 elseif s.kind == "TURNIN" then held = held - 1 end
        peak = math.max(peak, held)
      end
      return peak
    end

    it("without a cap, picks up everything at the giver first", function()
      local steps = Route.Order(F.context(LP, { questLog = {} }), world, { 201, 202, 203 }, { zone = 406, x = 40, y = 60 })
      assert.equal(3, heldAlong(steps, 0))
    end)

    it("with a full log, goes back to turn in before taking more quests", function()
      local ctx = F.context(LP, { questLog = {} })
      local steps, _, heldAtEnd = Route.Order(ctx, world, { 201, 202, 203 }, { zone = 406, x = 40, y = 60 },
        { cap = 1, held = 0 })
      assert.equal(1, heldAlong(steps, 0))
      assert.equal(0, Route.CapViolations(steps, 1, 0))
      assert.equal(0, heldAtEnd)
      -- One quest at a time: accept, do it, turn in, then the next.
      for i = 1, #steps, 3 do
        assert.same({ "ACCEPT", "OBJECTIVE", "TURNIN" }, { steps[i].kind, steps[i + 1].kind, steps[i + 2].kind })
      end
    end)

    it("counts quests already in the log against the cap", function()
      local ctx = F.context(LP) -- 104 is in the log
      local steps = Route.Order(ctx, world, { 104, 201 }, { zone = 17, x = 52, y = 31 }, { cap = 1, held = 1 })
      assert.equal("TURNIN:104", steps[1].key) -- must free a slot before accepting 201
      assert.equal(0, Route.CapViolations(steps, 1, 1))
    end)

    it("still builds a route when the log is already over the cap", function()
      local ctx = F.context(LP, { questLog = {} })
      local steps = Route.Order(ctx, world, { 201 }, { zone = 406, x = 40, y = 60 }, { cap = 1, held = 5 })
      assert.equal(3, #steps)
      assert.equal(1, Route.CapViolations(steps, 1, 5))
    end)

    it("Build passes the cap through both legs of the plan", function()
      local plan = Route.Build(F.context(LP), world, profiles, {
        currentZone = 17, targetZone = 406, quests = { 201, 202, 203 }, finishFirst = { 104 },
        start = { zone = 17, x = 52, y = 31 }, hub = { zone = 406, x = 40, y = 60 }, logCap = 2,
      }, { chainDepth = 0 })
      assert.is_true(heldAlong(plan.steps, 1) <= 2)
    end)
  end)

  describe("stops", function()
    it("groups accepts at one giver, nearby objectives, and travel into stops", function()
      local plan = Route.Build(F.context(LP), world, profiles, {
        currentZone = 17, targetZone = 406, quests = { 201, 202 }, finishFirst = { 104 },
        start = { zone = 17, x = 52, y = 31 }, grindRate = 3.9, hub = { zone = 406, x = 40, y = 60 },
      }, { chainDepth = 0 })
      local kinds = {}
      for i, stop in ipairs(plan.stops) do kinds[i] = stop.kind end
      assert.same({ "town", "travel", "town", "field", "town", "field", "town", "grind" }, kinds)
      for i, s in ipairs(plan.steps) do
        local stop = plan.stops[s.stop]
        assert.is_true(i >= stop.first and i <= stop.last)
      end
      local accepts = plan.stops[3]
      assert.same({ "ACCEPT:201", "ACCEPT:202" }, { plan.steps[accepts.first].key, plan.steps[accepts.last].key })
    end)

    it("splits steps of the same kind that are far apart", function()
      local steps = {
        { kind = "ACCEPT", key = "ACCEPT:1", quest = 1, point = { zone = 17, x = 10, y = 10 } },
        { kind = "ACCEPT", key = "ACCEPT:2", quest = 2, point = { zone = 17, x = 11, y = 10 } }, -- 20 yards
        { kind = "ACCEPT", key = "ACCEPT:3", quest = 3, point = { zone = 17, x = 60, y = 60 } },
        { kind = "ACCEPT", key = "ACCEPT:4", quest = 4 }, -- no location: stays with the stop before
      }
      local stops = Route.Group(world, steps)
      assert.equal(2, #stops)
      assert.same({ 1, 2 }, { stops[1].first, stops[1].last })
      assert.same({ 3, 4 }, { stops[2].first, stops[2].last })
      assert.equal(2, steps[4].stop)
    end)
  end)

  describe("saved routes", function()
    local function good()
      return { level = 26, zone = 406, skipped = {}, steps = {
        { kind = "ACCEPT", key = "ACCEPT:202", quest = 202, point = { zone = 406, x = 40, y = 60 } },
        { kind = "GRIND", key = "GRIND:27", untilLevel = 27 },
      } }
    end

    it("accepts a route the planner made", function()
      local plan = Route.Build(F.context(LP), world, profiles, {
        currentZone = 17, targetZone = 406, quests = { 202 }, start = { zone = 17, x = 52, y = 31 }, grindRate = 1,
      })
      plan.skipped = {}
      assert.is_true((Route.IsWellFormed(plan)))
      assert.is_true((Route.IsWellFormed(good())))
    end)

    it("rejects anything the guide could trip over, with a reason", function()
      local cases = {
        function() return "nope" end,
        function(r) r.steps = nil return r end,
        function(r) r.level = "26" return r end,
        function(r) r.skipped = 5 return r end,
        function(r) r.steps[1].kind = "EXPLODE" return r end,
        function(r) r.steps[1].key = nil return r end,
        function(r) r.steps[1].quest = "202" return r end,
        function(r) r.steps[1].point = { zone = 406, x = "40" } return r end,
        function(r) r.steps[2].untilLevel = nil return r end,
        function(r) r.steps[5] = r.steps[1] return r end, -- a hole: not a list
      }
      for i, break_ in ipairs(cases) do
        local ok, reason = Route.IsWellFormed(break_(good()))
        assert.is_false(ok, "case " .. i)
        assert.is_string(reason)
      end
    end)
  end)

  it("expanding chains never touches the real completed list", function()
    local ctx = F.context(LP)
    local before = LP.Util.Count(ctx.completed)
    Route.ExpandChains(ctx, world, profiles, 406, { 202 }, 0)
    assert.equal(before, LP.Util.Count(ctx.completed))
    assert.is_nil(ctx.completed[202])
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
        assert.near(Route.Cost(w, start, best), cost, 1e-6) -- the fast scoring agrees with Cost

        -- With a small log, the cap is never broken and the rules still hold.
        local cap = 1 + rand(3)
        local limits = { cap = cap, held = 0 }
        local capped = Route.NearestNeighbor(w, start, steps, preds, nil, limits)
        assert.equal(0, Route.CapViolations(capped, cap, 0))
        local improvedCapped = Route.Improve(w, start, capped, preds, nil, nil, nil, limits)
        assert.equal(0, Route.CapViolations(improvedCapped, cap, 0))
        assert.is_true(Route.IsValid(improvedCapped, preds))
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

    it("plans past a level-up: quests that open at the new level come after a level gate", function()
      local p = plan()
      local k = keys(p.steps)
      -- The first leg's quest XP (19800 needed from 8120) takes the character to 27, where Too Hard For
      -- Now (level 30) stops being too far above them.
      local gate = position(p.steps, "LEVEL:27")
      assert.is_not_nil(gate)
      assert.is_true(p.steps[gate].gate)
      assert.equal(27, p.steps[gate].untilLevel)
      assert.is_true(position(p.steps, "TURNIN:206") < gate)
      assert.is_true(gate < position(p.steps, "ACCEPT:204"))
      assert.equal("GRIND:" .. p.untilLevel, k[#k])
      assert.equal(28, p.untilLevel)
    end)

    it("records the XP it expects after every step", function()
      local p = plan()
      assert.same({ level = 26, xp = 8120, xpMax = 19800 }, p.start)
      assert.equal(#p.steps, #p.expect)
      for i = 2, #p.expect do
        assert.is_true(p.expect[i] >= p.expect[i - 1])
      end
      assert.equal(1450, p.expect[1]) -- turning in Harpy Raiders Again
      assert.is_true((Route.IsWellFormed(p)))
    end)

    it("adds no extra leg when nothing new opens up", function()
      local p = Route.Build(F.context(LP), world, profiles, {
        currentZone = 17, targetZone = 406, quests = { 201 }, start = { zone = 17, x = 52, y = 31 },
        grindRate = 3.9, hub = { zone = 406, x = 40, y = 60 },
      }, { chainDepth = 0 })
      assert.is_nil(position(p.steps, "LEVEL:27"))
      assert.equal("GRIND:27", p.steps[#p.steps].key)
    end)

    it("LevelLeg finds quests that open at a level and the level they need", function()
      local ctx = F.context(LP)
      local none = Route.LevelLeg(ctx, world, profiles, 406, {}, { level = 26, xp = 0 }, 0)
      assert.same({}, none)
      local ids, gate = Route.LevelLeg(ctx, world, profiles, 406, {}, { level = 27, xp = 0 }, 0)
      assert.same({ 204 }, ids)
      assert.equal(27, gate)
    end)

    it("rejects saved expectations that do not fit the steps", function()
      local p = plan()
      table.remove(p.expect)
      assert.is_false((Route.IsWellFormed(p)))
      p = plan()
      p.start = { level = "26" }
      assert.is_false((Route.IsWellFormed(p)))
    end)

    it("finishes first, travels, does the zone, then grinds", function()
      local p = plan()
      local k = keys(p.steps)
      assert.equal("TURNIN:104", k[1])
      assert.equal("GOTO:406", k[2])
      assert.equal("GRIND", p.steps[#k].kind)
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
