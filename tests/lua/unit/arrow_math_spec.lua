local addon = require("helpers.addon")

describe("ArrowMath", function()
  local LP, A, world
  local pi = math.pi

  before_each(function()
    LP = addon.load()
    A = LP.ArrowMath
    -- One zone where map +x is world west... kept simple: world x = map u * 1000 (north), y = map v * 1000 (west).
    world = LP.World.New({ quests = {}, zones = {} }, {
      [1] = { continent = 1, ox = 0, oy = 0, ux = 1000, uy = 0, vx = 0, vy = 1000 },
      [2] = { continent = 2, ox = 0, oy = 0, ux = 1000, uy = 0, vx = 0, vy = 1000 },
    })
  end)

  it("normalizes angles into (-pi, pi]", function()
    assert.near(0, A.Normalize(2 * pi), 1e-12)
    assert.near(pi, A.Normalize(-pi), 1e-12)
    assert.near(-pi / 2, A.Normalize(3 * pi / 2), 1e-12)
  end)

  it("points straight ahead when facing the target", function()
    -- Target due north (+x); facing north (0).
    local turn, yards = A.Relative(world, { zone = 1, x = 10, y = 10 }, { zone = 1, x = 20, y = 10 }, 0)
    assert.near(0, turn, 1e-12)
    assert.near(100, yards, 1e-9)
  end)

  it("turns left for a target to the west, and right for one to the east", function()
    local from = { zone = 1, x = 50, y = 50 }
    assert.near(pi / 2, (A.Relative(world, from, { zone = 1, x = 50, y = 60 }, 0)), 1e-12) -- west
    assert.near(-pi / 2, (A.Relative(world, from, { zone = 1, x = 50, y = 40 }, 0)), 1e-12) -- east
    -- Facing west already: a west target is straight ahead.
    assert.near(0, (A.Relative(world, from, { zone = 1, x = 50, y = 60 }, pi / 2)), 1e-12)
  end)

  it("returns nothing across continents, without geometry, or without facing", function()
    assert.is_nil((A.Relative(world, { zone = 1, x = 1, y = 1 }, { zone = 2, x = 1, y = 1 }, 0)))
    assert.is_nil((A.Relative(world, { zone = 3, x = 1, y = 1 }, { zone = 1, x = 1, y = 1 }, 0)))
    assert.is_nil((A.Relative(world, { zone = 1, x = 1, y = 1 }, { zone = 1, x = 2, y = 2 }, nil)))
  end)

  it("reports zero when standing on the target", function()
    assert.same({ 0, 0 }, { A.Relative(world, { zone = 1, x = 5, y = 5 }, { zone = 1, x = 5, y = 5 }, 1) })
  end)
end)
