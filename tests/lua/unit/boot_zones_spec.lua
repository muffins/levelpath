-- End to end through the bootstrap: login -> context -> data pack -> background ranking -> advice.
local addon = require("helpers.addon")
local wow = require("mocks.wow_api")
local F = require("fixtures.barrens_world")

describe("zone advice in game", function()
  local LP, api

  local function settle()
    for _ = 1, 200 do
      api.advance(16)
    end
  end

  local function printed(pattern)
    for _, line in ipairs(api.printed) do
      if line:find(pattern) then
        return line
      end
    end
    return nil
  end

  before_each(function()
    LP = addon.load()
    api = wow.new({
      map = { id = 1413, x = 0.52, y = 0.31 },
      quests = { { id = 104, title = "Harpy Raiders Again", complete = true,
                   objectives = { { text = "Harpy slain: 8/8", done = 8, need = 8, finished = true } } } },
      completed = { 601 },
    })
    api.LoadAddOn = function(name)
      assert.equal("LevelPath_Data_Horde", name)
      api.LevelPathData = { Horde = F.pack() }
      return true
    end
    api.CreateVector2D = function(x, y) return { x = x, y = y } end
    api.C_Map.GetWorldPosFromMapPos = function(uiMapId, v)
      for zone, g in pairs(F.geometry()) do
        if F.pack().zones[zone].uiMapId == uiMapId then
          return g.continent, { GetXY = function() return g.ox + v.x * g.ux + v.y * g.vx, g.oy + v.x * g.uy + v.y * g.vy end }
        end
      end
      return nil
    end
    LP.Boot(api)
  end)

  it("plans after login without blocking, then announces the move once", function()
    api.fire("PLAYER_LOGIN")
    assert.is_nil(LP.runtime.zones) -- planning happens over the next frames
    settle()
    assert.is_table(LP.runtime.zones)
    assert.equal("move", LP.runtime.zones.advice.action)
    local line = printed("Stonetalon Mountains looks")
    assert.is_not_nil(line)
    assert.matches("First finish: Harpy Raiders Again", line)

    local count = #api.printed
    api.fire("QUEST_ACCEPTED", 1)
    api.advance(LP.App.REFRESH_DEBOUNCE_MS + 16)
    settle()
    for i = count + 1, #api.printed do
      assert.is_nil(api.printed[i]:find("looks", 1, true), "advice should not repeat")
    end
  end)

  it("/lp zones prints the ranking", function()
    api.fire("PLAYER_LOGIN")
    settle()
    api.slash("zones")
    assert.is_not_nil(printed("1%. Stonetalon Mountains"))
    assert.is_not_nil(printed("The Barrens %(you are here%)"))
  end)

  it("/lp zones explains a missing data pack", function()
    api.LoadAddOn = function() return false, "MISSING" end
    api.fire("PLAYER_LOGIN")
    settle()
    api.slash("zones")
    assert.is_not_nil(printed("could not be loaded %(MISSING%)"))
  end)

  it("/lp zones asks to wait while planning", function()
    api.fire("PLAYER_LOGIN")
    api.slash("zones")
    assert.is_not_nil(printed("still planning"))
  end)
end)
