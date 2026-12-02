local addon = require("helpers.addon")
local F = require("fixtures.barrens_world")

describe("DataPack adapter", function()
  local LP

  before_each(function()
    LP = addon.load()
  end)

  it("names packs by faction", function()
    assert.equal("LevelPath_Data_Horde", LP.DataPack.Name("Horde"))
  end)

  it("returns an already-loaded pack without loading again", function()
    local pack = F.pack()
    local api = { LevelPathData = { Horde = pack }, LoadAddOn = function() error("should not load") end }
    assert.equal(pack, (LP.DataPack.Load(api, "Horde")))
  end)

  it("loads through C_AddOns.LoadAddOn when available", function()
    local loadedName
    local api = {}
    api.C_AddOns = { LoadAddOn = function(name)
      loadedName = name
      api.LevelPathData = { Horde = F.pack() }
      return true
    end }
    local pack, reason = LP.DataPack.Load(api, "Horde")
    assert.equal("LevelPath_Data_Horde", loadedName)
    assert.is_table(pack)
    assert.is_nil(reason)
  end)

  it("reports why a pack could not be loaded", function()
    assert.same({ nil, "MISSING" }, { LP.DataPack.Load({ LoadAddOn = function() return false, "MISSING" end }, "Horde") })
    assert.same({ nil, "the data pack loaded but published no data" },
      { LP.DataPack.Load({ LoadAddOn = function() return true end }, "Horde") })
    assert.same({ nil, "this client has no LoadAddOn API" }, { LP.DataPack.Load({}, "Horde") })
  end)
end)

describe("Geometry adapter", function()
  local LP

  local function vector(x, y)
    return { x = x, y = y, GetXY = function(self) return self.x, self.y end }
  end

  before_each(function()
    LP = addon.load()
  end)

  it("measures origin and both axes for each zone", function()
    local api = {
      CreateVector2D = vector,
      C_Map = {
        GetWorldPosFromMapPos = function(uiMapId, v)
          if uiMapId == 1413 then
            -- rotated: map x runs along world -y, map y along world +x
            return 1, vector(100 + v.y * 3000, 200 - v.x * 2000)
          end
          return nil
        end,
      },
    }
    local g = LP.Geometry.Measure(api, { [17] = { uiMapId = 1413 }, [406] = { uiMapId = 1442 }, [9] = { uiMapId = 0 } })
    assert.same({ continent = 1, ox = 100, oy = 200, ux = 0, uy = -2000, vx = 3000, vy = 0 }, g[17])
    assert.is_nil(g[406])
    assert.is_nil(g[9])
  end)

  it("skips maps whose corners fall on different continents", function()
    local api = {
      CreateVector2D = vector,
      C_Map = { GetWorldPosFromMapPos = function(_, v) return v.x > 0 and 2 or 1, vector(0, 0) end },
    }
    assert.same({}, LP.Geometry.Measure(api, { [17] = { uiMapId = 1413 } }))
  end)

  it("returns nothing without the map API", function()
    assert.same({}, LP.Geometry.Measure({}, { [17] = { uiMapId = 1413 } }))
  end)
end)
