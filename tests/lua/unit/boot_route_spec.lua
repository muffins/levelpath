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

  local function refresh(event)
    api.fire(event or "QUEST_ACCEPTED", 0)
    api.advance(LP.App.REFRESH_DEBOUNCE_MS + 16)
    settle()
  end

  local function view()
    return LP.runtime.view
  end

  local function heading()
    return view().heading:GetText()
  end

  local function lineTexts()
    local list = {}
    for i, line in ipairs(view().lines) do
      list[i] = line:GetText()
    end
    return list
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
    -- Flight points name the towns (Adapters/Places.lua).
    api.C_TaxiMap = { GetTaxiNodesForMap = function(uiMapId)
      if uiMapId == 1413 then
        return { { name = "Crossroads, The Barrens", position = { x = 0.52, y = 0.30 } } }
      end
      return {}
    end }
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

  ---Arrive in Stonetalon with 104 turned in (the start of the zone's quest stop).
  local function arriveInStonetalon(questLog)
    api._char.map = { id = 1442, x = 0.40, y = 0.60 }
    api._char.completed = { 601, 104 }
    api._char.quests = questLog or {}
    refresh("ZONE_CHANGED_NEW_AREA")
  end

  before_each(function()
    setup()
  end)

  it("builds a route after login: quest title as the heading, the instruction under it", function()
    api.fire("PLAYER_LOGIN")
    settle()
    assert.is_table(LP.runtime.route)
    assert.equal(406, LP.runtime.route.zone)
    assert.equal("Harpy Raiders Again", heading())
    assert.equal("Turn it in to Barrens Giver at Crossroads (52, 31).", view().instruction:GetText())
    assert.equal("At Barrens Giver, Crossroads (52, 31)", view().section:GetText())
    local lines = lineTexts()
    assert.equal("Turn in Harpy Raiders Again", lines[1])
    assert.equal("current", view().lines[1].state)
    assert.equal("Then: Travel to Stonetalon Mountains", lines[2])
    assert.matches("^Then: accept %d at Stonetalon Giver", lines[3])
    assert.matches("XP/hour in Stonetalon Mountains", view().status:GetText())
    assert.is_table(api.LevelPathCharDB.route) -- saved for /reload
    assert.is_string(api.LevelPathCharDB.route.pack)
  end)

  it("colors the current step yellow and strikes through finished steps at the same stop", function()
    api.fire("PLAYER_LOGIN")
    settle()
    arriveInStonetalon({ { id = 201, title = "Harpies of Stonetalon", complete = false,
                           objectives = { { text = "Harpy slain: 0/8", done = 0, need = 8, finished = false } } } })
    assert.equal("At Stonetalon Giver, central Stonetalon Mountains (40, 60)", view().section:GetText())
    local first, second = view().lines[1], view().lines[2]
    assert.equal("Accept Harpies of Stonetalon", first:GetText())
    assert.equal("done", first.state)
    assert.is_true(view().strikes[1].shown)
    assert.same(LP.StepFrame.COLORS.done, first.color)
    assert.equal("Accept Kobold Camp", second:GetText())
    assert.equal("current", second.state)
    assert.is_false(view().strikes[2].shown)
    assert.same(LP.StepFrame.COLORS.current, second.color)
    assert.equal("Kobold Camp", heading())
  end)

  it("advances as quests are turned in, without re-planning", function()
    api.fire("PLAYER_LOGIN")
    settle()
    local route = LP.runtime.route
    api._char.quests = {}
    api._char.completed = { 601, 104 }
    refresh()
    assert.equal(route, LP.runtime.route) -- same route object: progress, not a new plan
    assert.equal("Travel to Stonetalon Mountains", heading())
  end)

  it("counts a turn-in from the event even before the completed list catches up", function()
    api.fire("PLAYER_LOGIN")
    settle()
    api._char.quests = {}
    api.fire("QUEST_TURNED_IN", 104, 1450, 0)
    api.advance(LP.App.REFRESH_DEBOUNCE_MS + 16)
    settle()
    assert.equal("Travel to Stonetalon Mountains", heading())
  end)

  it("follows quest-log progress quickly without re-ranking zones", function()
    api.fire("PLAYER_LOGIN")
    settle()
    arriveInStonetalon({ { id = 201, title = "Harpies of Stonetalon", complete = false,
                           objectives = { { text = "Harpy slain: 0/8", done = 0, need = 8, finished = false } } } })
    local zonesUpdates, contexts = 0, 0
    LP.runtime.bus:On("LP_ZONES_UPDATED", function() zonesUpdates = zonesUpdates + 1 end)
    LP.runtime.bus:On("LP_CONTEXT_UPDATED", function() contexts = contexts + 1 end)
    api._char.quests[1].objectives[1].done = 3
    api.fire("QUEST_LOG_UPDATE")
    api.advance(LP.App.PROGRESS_DEBOUNCE_MS + 16)
    settle()
    assert.equal(1, contexts)
    assert.equal(0, zonesUpdates)
  end)

  it("ignores quest-log updates fired while the game is still loading", function()
    api.fire("QUEST_LOG_UPDATE")
    api.advance(LP.App.PROGRESS_DEBOUNCE_MS + 16)
    assert.is_nil(LP.runtime.ctx)
  end)

  it("records the XP each level needs, as the client reports it", function()
    api.fire("PLAYER_LOGIN")
    settle()
    local ctx = LP.runtime.ctx
    assert.equal(ctx.xpMax, LP.Store.ObservedXpMax(api, ctx.version)[ctx.level])
  end)

  it("re-plans after a level-up the route did not expect (XP from outside the plan)", function()
    api.fire("PLAYER_LOGIN")
    settle()
    local route = LP.runtime.route
    api._char.level = 27
    api.fire("PLAYER_LEVEL_UP", 27)
    api.advance(LP.App.REFRESH_DEBOUNCE_MS + 16)
    settle()
    assert.are_not.equal(route, LP.runtime.route)
    assert.equal(27, LP.runtime.route.level)
  end)

  it("refreshes after a loading screen that is not a login (leaving an instance)", function()
    api.fire("PLAYER_LOGIN")
    settle()
    local contexts = 0
    LP.runtime.bus:On("LP_CONTEXT_UPDATED", function() contexts = contexts + 1 end)
    api.fire("PLAYER_ENTERING_WORLD", true, false) -- the login itself: already handled
    api.advance(LP.App.REFRESH_DEBOUNCE_MS + 16)
    assert.equal(0, contexts)
    api.fire("PLAYER_ENTERING_WORLD", false, false)
    api.advance(LP.App.REFRESH_DEBOUNCE_MS + 16)
    assert.equal(1, contexts)
  end)

  it("skips the current step from the button and from /lp skip", function()
    api.fire("PLAYER_LOGIN")
    settle()
    view().skip:Click()
    assert.equal("Travel to Stonetalon Mountains", heading())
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
    assert.equal("Travel to Stonetalon Mountains", heading())
  end)

  it("re-plans a saved route that was built from another data pack", function()
    api.fire("PLAYER_LOGIN")
    settle()
    local saved = api.LevelPathCharDB
    local old = saved.route
    old.pack = "some-older-pack:1"
    setup()
    api.LevelPathCharDB = saved
    api.fire("PLAYER_LOGIN")
    settle()
    assert.are_not.equal(old, LP.runtime.route)
    assert.equal(LP.World.PackId(LP.runtime.world), LP.runtime.route.pack)
  end)

  it("drops a malformed saved route with a message instead of erroring", function()
    api.LevelPathCharDB = { schema = LP.Store.SCHEMA_VERSION, route = { steps = { { kind = "EXPLODE" } }, level = 26 } }
    api.fire("PLAYER_LOGIN")
    settle()
    assert.is_not_nil(printed("saved route was unreadable"))
    assert.equal("Harpy Raiders Again", heading())
  end)

  it("drops routes saved by 0.4 (schema 1) when upgrading", function()
    api.LevelPathCharDB = { schema = 1, settings = { hidden = nil }, dumps = {},
                            route = { steps = {}, level = 26, zone = 406, skipped = {} } }
    api.fire("PLAYER_LOGIN")
    assert.equal(LP.Store.SCHEMA_VERSION, api.LevelPathCharDB.schema)
    settle()
    assert.equal("Harpy Raiders Again", heading())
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
    assert.is_false(view():IsShown())
    assert.is_true(api.LevelPathCharDB.settings.hidden)
    api.slash("show")
    assert.is_true(view():IsShown())
    assert.is_nil(api.LevelPathCharDB.settings.hidden)
  end)

  it("minimizes to the title bar from the button, remembers it, and restores", function()
    api.fire("PLAYER_LOGIN")
    settle()
    view().minimize:Click()
    assert.is_true(view().minimized)
    assert.is_true(view():IsShown()) -- still on screen, just collapsed
    assert.equal(LP.StepFrame.MINIMIZED_HEIGHT, view().frame.height)
    assert.is_false(view().heading.shown)
    assert.equal("LevelPath: Harpy Raiders Again", view().title:GetText())
    assert.equal("+", view().minimize:GetText())
    assert.is_true(api.LevelPathCharDB.settings.minimized)

    local saved = api.LevelPathCharDB
    setup()
    api.LevelPathCharDB = saved
    api.fire("PLAYER_LOGIN")
    settle()
    assert.is_true(view().minimized)

    api.slash("min")
    assert.is_false(view().minimized)
    assert.equal(LP.StepFrame.HEIGHT, view().frame.height)
    assert.is_true(view().heading.shown)
    assert.equal("LevelPath", view().title:GetText())
    assert.is_nil(api.LevelPathCharDB.settings.minimized)
  end)

  it("points the built-in arrow at the current step when TomTom is absent", function()
    api.fire("PLAYER_LOGIN")
    settle()
    api._char.quests = {}
    api._char.completed = { 601, 104 }
    api._char.map = { id = 1413, x = 0.40, y = 0.31 } -- next step: travel to Stonetalon, to the west
    refresh()
    settle(20)
    assert.is_true(view().arrow.shown)
    assert.is_number(view().arrow.rotation)
    assert.matches("%d+ yd", view().distance:GetText())
  end)

  it("keeps the arrow and distance updated while minimized", function()
    api.fire("PLAYER_LOGIN")
    settle()
    view().minimize:Click()
    api._char.quests = {}
    api._char.completed = { 601, 104 }
    api._char.map = { id = 1413, x = 0.40, y = 0.31 }
    refresh()
    settle(20)
    assert.is_true(view().arrow.shown)
    assert.is_number(view().arrow.rotation)
    assert.matches("^%d+ yd$", view().distance:GetText())
    assert.is_true(view().distance.shown)
  end)

  it("uses TomTom instead of the built-in arrow when installed", function()
    local added = {}
    api.TomTom = { AddWaypoint = function(_, m, x, y) added[#added + 1] = { m, x, y } return "u" end,
                   RemoveWaypoint = function() end }
    api.fire("PLAYER_LOGIN")
    settle()
    assert.same({ 1413, 0.52, 0.31 }, added[#added])
    assert.is_false(view().arrow.shown)
  end)

  it("says so in the frame when there is no data pack", function()
    api.LoadAddOn = function() return false, "MISSING" end
    api.fire("PLAYER_LOGIN")
    settle()
    assert.equal("No quest data", heading())
    assert.matches("Install LevelPath_Data_Horde", view().instruction:GetText())
  end)
end)
