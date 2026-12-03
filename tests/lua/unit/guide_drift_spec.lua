-- When does the guide throw a route away? Levelling along the plan: no. Running ahead of it: yes.
local addon = require("helpers.addon")
local F = require("fixtures.barrens_world")

describe("Guide re-planning with the simulator", function()
  local LP, world, profiles, route, levelUpAt

  local function build()
    return LP.Route.Build(F.context(LP), world, profiles, {
      currentZone = 17, targetZone = 406, quests = { 202, 201, 203 }, finishFirst = { 104 },
      start = { zone = 17, x = 52, y = 31 }, grindRate = 3.9, grindPoint = { zone = 406, x = 35, y = 65 },
      hub = { zone = 406, x = 40, y = 60 },
    })
  end

  ---The character exactly as the route predicts right after step `j`, standing in Stonetalon.
  local function followed(j, extraXp)
    local completed, log = { [601] = true }, {}
    for i = 1, j do
      local s = route.steps[i]
      if s.kind == "TURNIN" then
        completed[s.quest], log[s.quest] = true, nil
      elseif s.kind == "ACCEPT" then
        log[s.quest] = { complete = false, objectives = { { done = 0, need = 8 } } }
      elseif s.kind == "OBJECTIVE" and log[s.quest] then
        log[s.quest].complete = true
      end
    end
    local xpFor = LP.Simulator.XpFor(F.context(LP), profiles)
    local state = LP.Simulator.Add({ level = 26, xp = 8120 }, route.expect[j] + (extraXp or 0), xpFor)
    return F.context(LP, { level = state.level, xp = state.xp, xpMax = xpFor(state.level),
                           completed = completed, questLog = log, mapId = 1442, x = 40, y = 60 })
  end

  local function rt()
    return { route = route, world = world, api = {}, guide = { replanRequested = false } }
  end

  before_each(function()
    LP = addon.load()
    world = F.world(LP)
    profiles = F.profiles(LP)
    route = build()
    route.skipped = {}
    route.pack = LP.World.PackId(world)
    levelUpAt = nil
    for j, gained in ipairs(route.expect) do
      if 8120 + gained >= 19800 then
        levelUpAt = j
        break
      end
    end
  end)

  it("the fixture route levels up part way through (sanity check for the tests below)", function()
    assert.is_number(levelUpAt)
    assert.equal("TURNIN", route.steps[levelUpAt].kind)
    assert.is_true(levelUpAt < #route.steps - 1)
  end)

  it("keeps the route through a level-up it predicted", function()
    local ctx = followed(levelUpAt)
    assert.equal(27, ctx.level)
    assert.is_false(LP.Guide.Drifted(rt(), ctx))
    assert.is_false(LP.Guide.NeedsReplan(rt(), ctx, nil))
  end)

  it("keeps the route when a little behind or ahead of the prediction", function()
    assert.is_false(LP.Guide.NeedsReplan(rt(), followed(levelUpAt, 5000), nil))
    assert.is_false(LP.Guide.NeedsReplan(rt(), followed(levelUpAt - 1, -3000), nil))
  end)

  it("re-plans when the character is well ahead of the route (a dungeon or a group)", function()
    local ctx = followed(2, 25000)
    local drifted, ahead = LP.Guide.Drifted(rt(), ctx)
    assert.is_true(drifted)
    assert.near(25000, ahead, 1)
    assert.is_true(LP.Guide.NeedsReplan(rt(), ctx, nil))
  end)

  it("waits until the character is out of the instance", function()
    local ctx = followed(2, 25000)
    ctx.mapId = 999999 -- a dungeon map the data pack does not know
    assert.is_false(LP.Guide.Drifted(rt(), ctx))
  end)

  it("re-plans once the character outgrows every level the route planned for", function()
    local ctx = followed(#route.steps)
    ctx.level = route.untilLevel + 1
    assert.is_true(LP.Guide.NeedsReplan(rt(), ctx, nil))
  end)

  it("still re-plans after every level for routes saved before the simulator", function()
    local ctx = followed(levelUpAt)
    route.expect, route.start, route.untilLevel = nil, nil, nil
    assert.is_true(LP.Guide.NeedsReplan(rt(), ctx, nil))
  end)
end)
