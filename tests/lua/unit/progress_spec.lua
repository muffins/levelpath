local addon = require("helpers.addon")
local F = require("fixtures.barrens_world")

describe("Progress", function()
  local LP, P, world, steps

  local function ctx(overrides)
    return F.context(LP, overrides)
  end

  local function currentKey(c, skipped)
    local i = P.Current(steps, c, world, skipped)
    return i and steps[i].key or nil
  end

  before_each(function()
    LP = addon.load()
    P = LP.Progress
    world = F.world(LP)
    steps = LP.Route.Build(ctx(), world, F.profiles(LP), {
      currentZone = 17, targetZone = 406, quests = { 202 }, finishFirst = { 104 },
      start = { zone = 17, x = 52, y = 31 }, grindRate = 3.9, hub = { zone = 406, x = 40, y = 60 },
    }, { chainDepth = 0 }).steps
    -- TURNIN:104, GOTO:406, ACCEPT:202, OBJECTIVE:202, TURNIN:202, GRIND:27
  end)

  it("starts at the first unfinished step", function()
    assert.equal("TURNIN:104", currentKey(ctx()))
  end)

  it("advances as the character's state changes, with no manual ticking", function()
    local c = ctx({ completed = { [601] = true, [104] = true }, questLog = {} })
    assert.equal("GOTO:406", currentKey(c))
    c = ctx({ completed = { [104] = true }, questLog = {}, mapId = 1442 })
    assert.equal("ACCEPT:202", currentKey(c))
    c = ctx({ completed = { [104] = true }, mapId = 1442,
              questLog = { [202] = { complete = false, objectives = { { done = 2, need = 8 } } } } })
    assert.equal("OBJECTIVE:202", currentKey(c))
    c.questLog[202].complete = true
    assert.equal("TURNIN:202", currentKey(c))
    c = ctx({ completed = { [104] = true, [202] = true }, questLog = {}, mapId = 1442 })
    assert.equal("GRIND:27", currentKey(c))
    c = ctx({ completed = { [104] = true, [202] = true }, questLog = {}, mapId = 1442, level = 27 })
    assert.is_nil(currentKey(c))
  end)

  it("treats travel as done once a later step is done, even outside the zone", function()
    local c = ctx({ completed = { [104] = true }, mapId = 1413,
                    questLog = { [202] = { complete = false, objectives = {} } } })
    assert.equal("OBJECTIVE:202", currentKey(c))
  end)

  it("goes back a step if a quest is abandoned", function()
    local c = ctx({ completed = { [104] = true }, mapId = 1442, questLog = {} })
    assert.equal("ACCEPT:202", currentKey(c))
  end)

  it("honors skips", function()
    assert.equal("GOTO:406", currentKey(ctx(), { ["TURNIN:104"] = true }))
  end)

  it("lists upcoming steps, skipping finished ones", function()
    local c = ctx({ completed = { [104] = true }, mapId = 1442, questLog = {} })
    local list = P.Upcoming(steps, c, world, { ["OBJECTIVE:202"] = true }, 3)
    local k = {}
    for i, s in ipairs(list) do k[i] = s.key end
    assert.same({ "ACCEPT:202", "TURNIN:202", "GRIND:27" }, k)
    assert.same({}, P.Upcoming(steps, ctx({ level = 27, completed = { [104] = true, [202] = true } }), world, nil, 3))
  end)
end)
