local addon = require("helpers.addon")
local F = require("fixtures.barrens_world")

describe("ZoneReport", function()
  local LP, R, world

  before_each(function()
    LP = addon.load()
    R = LP.ZoneReport
    world = F.world(LP)
  end)

  it("shortens numbers", function()
    assert.equal("41k", R.Short(41234))
    assert.equal("42k", R.Short(41500))
    assert.equal("950", R.Short(950))
  end)

  it("lists zones best-first, marking the current zone", function()
    local ranking = {
      { zone = 406, effectiveRate = 18600, quests = { 1, 2, 3 }, travelSeconds = 314 },
      { zone = 17, effectiveRate = 11500, quests = { 4 }, travelSeconds = 10 },
    }
    assert.same({
      "1. Stonetalon Mountains: ~19k XP/hour (3 quests, 5 min away)",
      "2. The Barrens (you are here): ~12k XP/hour (1 quests, here)",
    }, R.Lines(ranking, world, 17, 5))
    assert.equal(1, #R.Lines(ranking, world, 17, 1))
    assert.matches("no zones", R.Lines({}, world, 17)[1])
  end)

  it("words move advice with the gain and what to finish first", function()
    local advice = {
      action = "move", gainPct = 61, finishFirst = { 104 },
      current = { zone = 17, effectiveRate = 11500 }, best = { zone = 406, effectiveRate = 18600 },
    }
    assert.equal("Stonetalon Mountains looks 61% faster than The Barrens (~19k XP/hour). "
      .. "First finish: Harpy Raiders Again.", R.AdviceLine(advice, world))
  end)

  it("words advice from a zone with nothing to do, and truncates long lists", function()
    local advice = { action = "move", finishFirst = { 101, 102, 103, 104 }, best = { zone = 406, effectiveRate = 18600 } }
    assert.equal("Head to Stonetalon Mountains (~19k XP/hour). First finish: Boar Trouble, Raptor Thieves, "
      .. "Raptor Horns, +1 more.", R.AdviceLine(advice, world))
  end)

  it("says nothing for stay advice", function()
    assert.is_nil(R.AdviceLine({ action = "stay" }, world))
    assert.is_nil(R.AdviceLine(nil, world))
  end)

  it("keys advice by action and destination", function()
    assert.equal("move:406", R.AdviceKey({ action = "move", best = { zone = 406 } }))
    assert.equal("stay", R.AdviceKey({ action = "stay" }))
    assert.equal("none", R.AdviceKey(nil))
  end)
end)
