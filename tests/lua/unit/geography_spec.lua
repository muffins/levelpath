local addon = require("helpers.addon")
local F = require("fixtures.barrens_world")

describe("Geography", function()
  local LP, Geo, world

  before_each(function()
    LP = addon.load()
    Geo = LP.Geography
    world = F.world(LP)
  end)

  it("maps map percent to world yards", function()
    local c, x, y = Geo.ToWorld(world, { zone = 17, x = 52, y = 31 })
    assert.equal(1, c)
    assert.near(1040, x, 1e-9)
    assert.near(930, y, 1e-9)
    assert.is_nil(Geo.ToWorld(world, { zone = 999, x = 1, y = 1 }))
  end)

  it("handles map axes that are rotated against world axes", function()
    world.geometry[17] = { continent = 1, ox = 100, oy = 200, ux = 0, uy = -2000, vx = 3000, vy = 0 }
    local _, x, y = Geo.ToWorld(world, { zone = 17, x = 50, y = 10 })
    assert.near(400, x, 1e-9)
    assert.near(-800, y, 1e-9)
  end)

  it("measures distance across zones on one continent", function()
    -- Barrens (52,31) -> world (1040, 930); Stonetalon (40,60) -> world (-1160, 960)
    local d = Geo.Distance(world, { zone = 17, x = 52, y = 31 }, { zone = 406, x = 40, y = 60 })
    assert.near(math.sqrt(2200 ^ 2 + 30 ^ 2), d, 1e-6)
  end)

  it("returns nil distance across continents, and uses the boat time instead", function()
    world.geometry[406].continent = 2
    local a, b = { zone = 17, x = 50, y = 50 }, { zone = 406, x = 50, y = 50 }
    assert.is_nil(Geo.Distance(world, a, b))
    assert.equal(Geo.DEFAULTS.crossContinentSeconds, Geo.TravelSeconds(world, a, b))
  end)

  it("falls back to an assumed zone size without geometry", function()
    local bare = LP.World.New(F.pack(), {})
    local d = Geo.Distance(bare, { zone = 17, x = 0, y = 0 }, { zone = 17, x = 30, y = 40 })
    assert.near(0.5 * Geo.DEFAULTS.assumedZoneYards, d, 1e-9)
    assert.equal(Geo.DEFAULTS.unknownSeconds, Geo.TravelSeconds(bare, { zone = 17, x = 1, y = 1 }, { zone = 406, x = 1, y = 1 }))
    assert.equal(Geo.DEFAULTS.unknownSeconds, Geo.TravelSeconds(bare, nil, { zone = 17, x = 1, y = 1 }))
  end)

  it("converts distance to seconds at run speed, with options merged once", function()
    local a, b = { zone = 17, x = 0, y = 0 }, { zone = 17, x = 35, y = 0 } -- 700 yards
    assert.near(100, Geo.TravelSeconds(world, a, b), 1e-9)
    assert.near(50, Geo.TravelSeconds(world, a, b, Geo.Options({ runYardsPerSecond = 14 })), 1e-9)
  end)

  it("sums a path, skipping missing points", function()
    local p = { zone = 17, x = 0, y = 0 }
    local q = { zone = 17, x = 35, y = 0 }
    assert.near(200, Geo.PathSeconds(world, { p, nil, q, p }), 1e-9)
    assert.equal(0, Geo.PathSeconds(world, {}))
  end)

  it("finds entity centers and centroids within one zone", function()
    assert.same({ zone = 17, x = 52, y = 31 }, Geo.EntityPoint(world, "npc", 1001))
    assert.is_nil(Geo.EntityPoint(world, "object", 1))
    local c = Geo.Centroid({ { zone = 17, x = 10, y = 10 }, { zone = 406, x = 90, y = 90 }, { zone = 17, x = 30, y = 50 } })
    assert.same({ zone = 17, x = 20, y = 30 }, c)
    assert.is_nil(Geo.Centroid({}))
  end)
end)
