local addon = require("helpers.addon")
local wow = require("mocks.wow_api")

describe("Boot and slash commands", function()
  local LP, api

  local function lastPrint()
    return api.printed[#api.printed]
  end

  before_each(function()
    LP = addon.load()
    api = wow.new()
    LP.Boot(api)
  end)

  it("does not auto-boot when CreateFrame is absent (test loading)", function()
    local fresh = addon.load()
    assert.is_nil(fresh.runtime)
  end)

  it("registers the game events it needs", function()
    local frame = api.frames[1]
    for _, event in ipairs({ "PLAYER_LOGIN", "PLAYER_LEVEL_UP", "QUEST_TURNED_IN", "QUEST_ACCEPTED", "QUEST_REMOVED" }) do
      assert.is_true(frame.events[event], event)
    end
  end)

  it("reads the character at login and creates saved variables", function()
    local updates = {}
    LP.runtime.bus:On("LP_CONTEXT_UPDATED", function(ctx, reason) updates[#updates + 1] = reason .. ":" .. ctx.level end)
    api.fire("PLAYER_LOGIN")
    assert.same({ "login:26" }, updates)
    assert.is_table(api.LevelPathDB)
    assert.is_table(api.LevelPathCharDB.settings)
  end)

  it("debounces a burst of quest events into one refresh", function()
    api.fire("PLAYER_LOGIN")
    local count = 0
    LP.runtime.bus:On("LP_CONTEXT_UPDATED", function() count = count + 1 end)
    api.fire("QUEST_ACCEPTED", 1)
    api.advance(100)
    api.fire("QUEST_TURNED_IN", 2)
    api.advance(100)
    api._char.level = 27
    api.fire("PLAYER_LEVEL_UP", 27)
    api.advance(100)
    assert.equal(0, count)
    api.advance(LP.App.REFRESH_DEBOUNCE_MS)
    assert.equal(1, count)
    assert.equal(27, LP.runtime.ctx.level)
  end)

  it("/lp prints a status line", function()
    api.fire("PLAYER_LOGIN")
    api.slash("")
    assert.matches("Tauren WARRIOR %(PROTECTION%), level 26", lastPrint())
  end)

  it("/lp dump stores the context with a label", function()
    api.fire("PLAYER_LOGIN")
    api.slash("dump after dungeon")
    local dumps = api.LevelPathCharDB.dumps
    assert.equal(1, #dumps)
    assert.equal("after dungeon", dumps[1].label)
    assert.equal(26, dumps[1].context.level)
  end)

  it("/lp dump clear forgets saved contexts", function()
    api.fire("PLAYER_LOGIN")
    api.slash("dump one")
    api.slash("dump two")
    api.slash("dump clear")
    assert.matches("removed 2 saved contexts", lastPrint())
    assert.same({}, api.LevelPathCharDB.dumps)
  end)

  it("registers progress and loading-screen events", function()
    local frame = api.frames[1]
    for _, event in ipairs({ "QUEST_LOG_UPDATE", "PLAYER_XP_UPDATE", "PLAYER_ENTERING_WORLD" }) do
      assert.is_true(frame.events[event], event)
    end
  end)

  it("/lp spec overrides and restores spec detection", function()
    api.fire("PLAYER_LOGIN")
    api.slash("spec arms")
    assert.equal("ARMS", LP.runtime.ctx.spec)
    api.slash("spec auto")
    assert.equal("PROTECTION", LP.runtime.ctx.spec)
    api.slash("spec healer")
    assert.matches("unknown spec", lastPrint())
  end)

  it("prints help for unknown commands", function()
    api.slash("bogus")
    assert.matches("commands:", lastPrint())
  end)

  it("reports a read failure instead of raising", function()
    api.UnitRace = function() return "Mystery", "Mystery", 42 end
    api.fire("PLAYER_LOGIN")
    assert.matches("could not read your character", lastPrint())
  end)
end)
