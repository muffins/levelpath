local addon = require("helpers.addon")
local F = require("fixtures.barrens_world")

describe("Panel", function()
  local LP, Panel, world, route

  local function ctx(overrides)
    return F.context(LP, overrides)
  end

  local function texts(model)
    local list = {}
    for i, line in ipairs(model.lines) do list[i] = line.text end
    return list
  end

  local function states(model)
    local list = {}
    for i, line in ipairs(model.lines) do list[i] = line.state end
    return list
  end

  before_each(function()
    LP = addon.load()
    Panel = LP.Panel
    world = F.world(LP)
    route = LP.Route.Build(ctx(), world, F.profiles(LP), {
      currentZone = 17, targetZone = 406, quests = { 201, 202 }, finishFirst = { 104 },
      start = { zone = 17, x = 52, y = 31 }, grindRate = 3.9, hub = { zone = 406, x = 40, y = 60 },
    }, { chainDepth = 0 })
    route.skipped = {}
  end)

  it("heads with the quest title and explains the step underneath", function()
    local m = Panel.Build(route, ctx(), world)
    assert.is_false(m.finished)
    assert.equal("Harpy Raiders Again", m.heading)
    assert.equal("Turn it in to Barrens Giver at Crossroads (52, 31).", m.instruction)
    assert.equal("At Barrens Giver, Crossroads (52, 31)", m.section)
    assert.equal("TURNIN:104", m.current.key)
  end)

  it("lists the current stop, then one line per later stop", function()
    -- The giver (40, 60) stands between the harpies (45, 55) and the kobolds (35, 65), so the route
    -- turns Harpies in on the way past instead of carrying it to the end.
    local m = Panel.Build(route, ctx(), world)
    assert.same({
      "Turn in Harpy Raiders Again",
      "Then: Travel to Stonetalon Mountains",
      "Then: accept 2 at Stonetalon Giver, central Stonetalon Mountains (40, 60)",
      "Then: Harpies of Stonetalon",
      "Then: turn in 1 at Stonetalon Giver, central Stonetalon Mountains (40, 60)",
      "Then: Kobold Camp",
    }, texts(m))
    assert.same({ "current", "next", "next", "next", "next", "next" }, states(m))
  end)

  it("marks finished steps of the current stop as done and moves on by itself", function()
    local c = ctx({ completed = { [104] = true }, mapId = 1442, x = 40, y = 60,
                    questLog = { [201] = { complete = false, objectives = { { done = 0, need = 8 } } } } })
    local m = Panel.Build(route, c, world)
    assert.equal("Kobold Camp", m.heading)
    assert.equal("Accept the quest from Stonetalon Giver in central Stonetalon Mountains (40, 60).", m.instruction)
    assert.same({ "Accept Harpies of Stonetalon", "Accept Kobold Camp" }, { m.lines[1].text, m.lines[2].text })
    assert.same({ "done", "current" }, { m.lines[1].state, m.lines[2].state })
  end)

  it("treats skipped steps as done", function()
    route.skipped["TURNIN:104"] = true
    local m = Panel.Build(route, ctx(), world)
    assert.equal("Travel to Stonetalon Mountains", m.heading)
  end)

  it("describes objectives with live counts, and grinding", function()
    local c = ctx({ completed = { [104] = true }, mapId = 1442, x = 40, y = 60, questLog = {
      [201] = { complete = false, objectives = { { done = 3, need = 8 } } },
      [202] = { complete = false, objectives = { { done = 0, need = 8 } } } } })
    local m = Panel.Build(route, c, world)
    assert.matches("^Objectives in central Stonetalon Mountains %(", m.section)
    assert.matches("^Kill ", m.instruction)
    assert.matches("%[%d/8%]", m.instruction)
    local done = ctx({ completed = { [104] = true, [201] = true, [202] = true }, mapId = 1442, questLog = {} })
    local g = Panel.Build(route, done, world)
    assert.equal("Grind to level 27", g.heading)
    assert.matches("until you reach level 27", g.instruction)
  end)

  it("never returns more lines than asked for", function()
    assert.equal(3, #Panel.Build(route, ctx(), world, 3).lines)
  end)

  it("reports a finished route", function()
    local c = ctx({ level = 27, completed = { [104] = true, [201] = true, [202] = true }, questLog = {} })
    local m = Panel.Build(route, c, world)
    assert.is_true(m.finished)
    assert.same({}, m.lines)
  end)

  it("works for a saved route from before stops existed", function()
    route.stops = nil
    local m = Panel.Build(route, ctx(), world)
    assert.equal("Harpy Raiders Again", m.heading)
    assert.is_table(route.stops)
  end)
end)
