local addon = require("helpers.addon")
local F = require("fixtures.barrens_world")

describe("Simulator", function()
  local LP, Sim, world, profiles

  before_each(function()
    LP = addon.load()
    Sim = LP.Simulator
    world = F.world(LP)
    profiles = F.profiles(LP)
  end)

  local function step(kind, quest, extra)
    local s = { kind = kind, quest = quest, key = kind .. ":" .. tostring(quest) }
    for k, v in pairs(extra or {}) do s[k] = v end
    return s
  end

  describe("XpFor", function()
    it("uses the client's number for the current level, then levels seen before, then the table", function()
      local xpFor = Sim.XpFor(F.context(LP, { level = 26, xpMax = 19800 }), profiles, { [27] = 40000 })
      assert.equal(19800, xpFor(26))
      assert.equal(40000, xpFor(27))
      assert.equal(LP.VersionClassic.XP_TO_LEVEL[28], xpFor(28))
      assert.equal(41400, xpFor(28))
    end)

    it("has nothing to give at the level cap", function()
      local xpFor = Sim.XpFor(F.context(LP, { level = 59, maxLevel = 60 }), profiles)
      assert.is_number(xpFor(59))
      assert.is_nil(xpFor(60))
    end)
  end)

  it("levels up as often as the XP covers, and stops at the cap", function()
    local xpFor = function(level) if level >= 30 then return nil end return 1000 end
    local s = Sim.Add({ level = 27, xp = 900 }, 1250, xpFor)
    assert.same({ level = 29, xp = 150 }, s)
    s = Sim.Add(s, 5000, xpFor)
    assert.same({ level = 30, xp = 0 }, s)
  end)

  it("measures XP across levels as differences of totals", function()
    local xpFor = function() return 1000 end
    assert.equal(1300, Sim.Total(28, 300, xpFor) - Sim.Total(27, 0, xpFor))
  end)

  it("gives kill XP at objectives and quest XP at turn-in, at the level you will be by then", function()
    local ctx = F.context(LP, { level = 27, xp = 19700, xpMax = 19800, questLog = {} })
    local walk = Sim.Walk(ctx, world, profiles, { step("TURNIN", 201), step("TURNIN", 104) })
    -- 201 (level 25) at 27: full 2100 XP, and a level-up to 28.
    assert.same({ level = 28, xp = 2000, gained = 2100 }, walk.after[1])
    -- 104 (level 22) at 28 is six levels below: 80% of 1450, rounded = 1150.
    assert.equal(2100 + 1150, walk.after[2].gained)
    local kills = Sim.Walk(F.context(LP), world, profiles, { step("OBJECTIVE", 201) })
    assert.is_true(kills.gained > 0)
  end)

  it("fills a grind step exactly up to its level", function()
    local ctx = F.context(LP, { level = 26, xp = 8120, xpMax = 19800 })
    local walk = Sim.Walk(ctx, world, profiles, { { kind = "GRIND", key = "GRIND:28", untilLevel = 28 } })
    assert.same({ level = 28, xp = 0, gained = (19800 - 8120) + 38900 }, walk.after[1])
    local done = Sim.Walk(F.context(LP, { level = 29 }), world, profiles, { { kind = "GRIND", key = "G", untilLevel = 28 } })
    assert.equal(0, done.gained)
  end)

  it("says how far ahead of a route's prediction the character is", function()
    local xpFor = function() return 1000 end
    local route = { start = { level = 26, xp = 500 }, expect = { 100, 600, 1600 } }
    assert.equal(0, Sim.Ahead(route, { level = 26, xp = 1100 }, xpFor, 2))
    assert.equal(-1000, Sim.Ahead(route, { level = 26, xp = 1100 }, xpFor, 3))
    assert.equal(2000, Sim.Ahead(route, { level = 29, xp = 100 }, xpFor, 2)) -- 2600 earned, 600 expected
    assert.is_nil(Sim.Ahead({}, { level = 26, xp = 0 }, xpFor, 1))
    -- The start level counts at the size the client reported when the route was planned.
    route.start.xpMax = 600
    assert.equal(1600, Sim.Ahead(route, { level = 29, xp = 100 }, xpFor, 2)) -- 100 + 1000 + 1000 + 100 earned
  end)
end)
