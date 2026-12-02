-- End to end: login -> zones -> route -> step frame, then progress driven only by game state.
local addon = require("helpers.addon")
local wow = require("mocks.wow_api")
local F = require("fixtures.barrens_world")

describe("route guide in game", function()
  local LP, api

  local function settle(frames)
    for _ = 1, frames or 300 do
      api.advance(16)
    end
  end

  local function refresh()
    api.fire("QUEST_ACCEPTED", 0)
    api.advance(LP.REFRESH_DEBOUNCE_MS + 16)
    settle()
  end

  local function currentText()
    return LP.runtime.view.current:GetText()
  end

  local function printed(pattern)
    for _, line in ipairs(api.printed) do
      if line:find(pattern) then return line end
    end
    return nil
  end

  local function setup(overrides)
    LP = addon.load()
    api = wow.new(overrides or {
      map = { id = 1413, x = 0.52, y = 0.31 },
      quests = { { id = 104, title = "Harpy Raiders Again", complete = true,
                   objectives = { { text = "Harpy slain: 8/8", done = 8, need = 8, finished = true } } } },
      completed = { 601 },
    })
    api.LoadAddOn = function()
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
  end

  before_each(function()
    setup()
  end)

  it("builds a route after login and shows the first step", function()
    api.fire("PLAYER_LOGIN")
    settle()
    assert.is_table(LP.runtime.route)
    assert.equal(406, LP.runtime.route.zone)
    assert.equal("Turn in Harpy Raiders Again to Barrens Giver (52, 31)", currentText())
    assert.matches("Travel to Stonetalon Mountains", LP.runtime.view.upcoming[1]:GetText())
    assert.matches("XP/hour in Stonetalon Mountains", LP.runtime.view.status:GetText())
    assert.is_table(api.LevelPathCharDB.route) -- saved for /reload
  end)

  it("advances as quests are turned in, without re-planning", function()
    api.fire("PLAYER_LOGIN")
    settle()
    local route = LP.runtime.route
    api._char.quests = {}
    api._char.completed = { 601, 104 }
    refresh()
    assert.equal(route, LP.runtime.route) -- same route object: progress, not a new plan
    assert.matches("^Travel to Stonetalon Mountains", currentText())
  end)

  it("counts a turn-in from the event even before the completed list catches up", function()
    api.fire("PLAYER_LOGIN")
    settle()
    api._char.quests = {}
    api.fire("QUEST_TURNED_IN", 104, 1450, 0)
    api.advance(LP.REFRESH_DEBOUNCE_MS + 16)
    settle()
    assert.matches("^Travel to Stonetalon Mountains", currentText())
  end)

  it("re-plans after a level-up", function()
    api.fire("PLAYER_LOGIN")
    settle()
    local route = LP.runtime.route
    api._char.level = 27
    api.fire("PLAYER_LEVEL_UP", 27)
    api.advance(LP.REFRESH_DEBOUNCE_MS + 16)
    settle()
    assert.are_not.equal(route, LP.runtime.route)
    assert.equal(27, LP.runtime.route.level)
  end)

  it("skips the current step from the button and from /lp skip", function()
    api.fire("PLAYER_LOGIN")
    settle()
    LP.runtime.view.skip:Click()
    assert.matches("^Travel to", currentText())
    api.slash("skip")
    assert.is_not_nil(printed("skipped: Travel to Stonetalon Mountains"))
    assert.is_true(LP.runtime.route.skipped["GOTO:406"])
  end)

  it("/lp replan builds a new route", function()
    api.fire("PLAYER_LOGIN")
    settle()
    local route = LP.runtime.route
    api.slash("replan")
    settle()
    assert.are_not.equal(route, LP.runtime.route)
  end)

  it("restores the saved route after a reload instead of re-planning", function()
    api.fire("PLAYER_LOGIN")
    settle()
    local saved = api.LevelPathCharDB
    saved.route.skipped["TURNIN:104"] = true
    setup()
    api.LevelPathCharDB = saved
    api.fire("PLAYER_LOGIN")
    assert.equal(saved.route, LP.runtime.route)
    settle()
    assert.equal(saved.route, LP.runtime.route)
    assert.matches("^Travel to", currentText())
  end)

  it("/lp route lists the next steps", function()
    api.fire("PLAYER_LOGIN")
    settle()
    api.slash("route")
    assert.is_not_nil(printed("next steps in Stonetalon Mountains"))
    assert.is_not_nil(printed("1%. Turn in Harpy Raiders Again"))
  end)

  it("/lp hide and /lp show toggle the frame and remember it", function()
    api.fire("PLAYER_LOGIN")
    settle()
    api.slash("hide")
    assert.is_false(LP.runtime.view:IsShown())
    assert.is_true(api.LevelPathCharDB.settings.hidden)
    api.slash("show")
    assert.is_true(LP.runtime.view:IsShown())
    assert.is_nil(api.LevelPathCharDB.settings.hidden)
  end)

  it("points the built-in arrow at the current step when TomTom is absent", function()
    api.fire("PLAYER_LOGIN")
    settle()
    api._char.quests = {}
    api._char.completed = { 601, 104 }
    api._char.map = { id = 1413, x = 0.40, y = 0.31 } -- next step: travel to Stonetalon, to the west
    refresh()
    settle(20)
    assert.is_true(LP.runtime.view.arrow.shown)
    assert.is_number(LP.runtime.view.arrow.rotation)
    assert.matches("%d+ yd", LP.runtime.view.distance:GetText())
  end)

  it("uses TomTom instead of the built-in arrow when installed", function()
    local added = {}
    api.TomTom = { AddWaypoint = function(_, m, x, y) added[#added + 1] = { m, x, y } return "u" end,
                   RemoveWaypoint = function() end }
    api.fire("PLAYER_LOGIN")
    settle()
    assert.same({ 1413, 0.52, 0.31 }, added[#added])
    assert.is_false(LP.runtime.view.arrow.shown)
  end)

  it("says so in the frame when there is no data pack", function()
    api.LoadAddOn = function() return false, "MISSING" end
    api.fire("PLAYER_LOGIN")
    settle()
    assert.matches("No quest data: install LevelPath_Data_Horde", currentText())
  end)
end)
