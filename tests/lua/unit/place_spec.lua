-- A few words about where a point is: a named area or town, a direction from a town, or a part of
-- the zone. Barrens geometry in the fixture: 1% of x is 20 yards, 1% of y is 30 yards.
local addon = require("helpers.addon")
local F = require("fixtures.barrens_world")

describe("Place", function()
  local LP, P, world

  local function describe_(zone, x, y, area)
    return P.Describe(world, { zone = zone, x = x, y = y }, area)
  end

  before_each(function()
    LP = addon.load()
    P = LP.Place
    world = F.world(LP)
  end)

  it("names the town a point is in", function()
    local p = describe_(17, 52.5, 30.5)
    assert.equal("at Crossroads", p.phrase)
    assert.equal("Crossroads", p.name)
    assert.is_false(p.namesZone)
  end)

  it("says near a town, then which side of it", function()
    assert.equal("near Crossroads", describe_(17, 52, 40).phrase) -- 300 yd south
    assert.equal("west of Crossroads", describe_(17, 25, 30).phrase) -- 540 yd west
    assert.equal("northeast of Crossroads", describe_(17, 80, 10).phrase)
    assert.equal("south of Crossroads", describe_(17, 53, 60).phrase)
  end)

  it("falls back to the part of the zone, with the article where the zone has one", function()
    assert.equal("in the southern Barrens", describe_(17, 50, 95).phrase) -- 1950 yd from the town
    local p = describe_(406, 40, 60)
    assert.equal("in central Stonetalon Mountains", p.phrase)
    assert.equal("central Stonetalon Mountains", p.name)
    assert.is_true(p.namesZone)
    assert.equal("in southwestern Stonetalon Mountains", describe_(406, 20, 80).phrase)
    assert.equal("in northeastern Stonetalon Mountains", describe_(406, 80, 15).phrase)
  end)

  it("prefers the area the game names at that spot", function()
    local p = describe_(17, 45, 38, "The Forgotten Pools")
    assert.equal("in the Forgotten Pools", p.phrase)
    assert.equal("the Forgotten Pools", p.name)
    assert.equal("in Lushwater Oasis", describe_(17, 45, 38, "Lushwater Oasis").phrase)
  end)

  it("ignores an area name that is just the zone's own name", function()
    assert.equal("at Crossroads", describe_(17, 52.5, 30.5, "The Barrens").phrase)
  end)

  it("works without measured geometry, using an assumed zone size", function()
    world = F.world(LP, {})
    assert.equal("at Crossroads", describe_(17, 52.5, 30.5).phrase)
    assert.equal("in the southwestern Barrens", describe_(17, 5, 99).phrase)
  end)
end)

describe("Places adapter", function()
  local LP

  before_each(function()
    LP = addon.load()
  end)

  local function vector(x, y)
    return { x = x, y = y, GetXY = function() return x, y end }
  end

  it("reads towns from the flight points on each zone's map, without the zone suffix", function()
    local api = { C_TaxiMap = { GetTaxiNodesForMap = function(uiMapId)
      if uiMapId == 1413 then
        return { { name = "Crossroads, The Barrens", position = vector(0.52, 0.30) },
                 { name = "Ratchet, The Barrens", position = vector(0.63, 0.37) },
                 { name = "Crossroads, The Barrens", position = vector(0.52, 0.30) } }
      end
      return {}
    end } }
    local towns = LP.Places.Towns(api, F.pack().zones)
    assert.same({ { name = "Crossroads", x = 52, y = 30 }, { name = "Ratchet", x = 63, y = 37 } }, towns[17])
    assert.is_nil(towns[406])
  end)

  it("returns no towns when the client has no flight point API, or it fails", function()
    assert.same({}, LP.Places.Towns({}, F.pack().zones))
    local api = { C_TaxiMap = { GetTaxiNodesForMap = function() error("boom") end } }
    assert.same({}, LP.Places.Towns(api, F.pack().zones))
  end)

  it("names an explored area at a point", function()
    local asked
    local api = {
      CreateVector2D = function(x, y) return vector(x, y) end,
      C_MapExplorationInfo = { GetExploredAreaIDsAtPosition = function(uiMapId, v)
        asked = { uiMapId, v.x, v.y }
        return { 380 }
      end },
      C_Map = { GetAreaInfo = function(id) return id == 380 and "The Crossroads" or nil end },
    }
    local world = F.world(LP)
    assert.equal("The Crossroads", LP.Places.AreaAt(api, world, { zone = 17, x = 52, y = 30 }))
    assert.same({ 1413, 0.52, 0.30 }, asked)
    assert.is_nil(LP.Places.AreaAt({}, world, { zone = 17, x = 52, y = 30 }))
    assert.is_nil(LP.Places.AreaAt(api, world, { zone = 9999, x = 1, y = 1 }))
  end)
end)
