local addon = require("helpers.addon")
local wow = require("mocks.wow_api")

describe("ContextReader", function()
  local LP, Reader

  before_each(function()
    LP = addon.load()
    Reader = LP.ContextReader
  end)

  for _, style in ipairs({ "modern", "classic" }) do
    describe("with the " .. style .. " quest-log API", function()
      local api
      before_each(function() api = wow.new({ style = style }) end)

      it("reads the quest log, skipping headers", function()
        local log = Reader.ReadQuestLog(api)
        assert.same({ 867, 881 }, LP.Util.SortedKeys(log))
        assert.is_false(log[881].complete)
        assert.same({ { done = 0, need = 1, finished = false } }, log[881].objectives)
        assert.is_true(log[867].complete)
        assert.same({ { done = 8, need = 8, finished = true } }, log[867].objectives)
      end)

      it("reads completed quests", function()
        local completed, known = Reader.ReadCompleted(api)
        assert.same({ [840] = true, [844] = true }, completed)
        assert.is_true(known)
      end)

      it("builds the full context", function()
        local ctx = Reader.Read(api)
        assert.equal("forever", ctx.version)
        assert.equal("Horde", ctx.faction)
        assert.equal(6, ctx.raceId)
        assert.equal("WARRIOR", ctx.classToken)
        assert.equal("PROTECTION", ctx.spec)
        assert.equal(26, ctx.level)
        assert.equal(8120, ctx.xp)
        assert.equal(19800, ctx.xpMax)
        assert.equal(4000, ctx.rested)
        assert.equal(60, ctx.maxLevel)
        assert.equal(1413, ctx.mapId)
        assert.near(51.2, ctx.x, 1e-9)
        assert.near(30.4, ctx.y, 1e-9)
        assert.equal(1764633600, ctx.capturedAt)
      end)
    end)
  end

  it("reports an unknown completed list when the client has no API for it", function()
    local api = wow.new({ style = "modern" })
    api.C_QuestLog.GetAllCompletedQuestIDs = nil
    local completed, known = Reader.ReadCompleted(api)
    assert.same({}, completed)
    assert.is_false(known)
    assert.is_false(Reader.Read(api).completedKnown)
  end)

  it("reads the quest log size when the client reports it", function()
    assert.equal(25, Reader.Read(wow.new({ questLogMax = 25 })).questLogMax)
    assert.is_nil(Reader.Read(wow.new()).questLogMax)
    assert.is_nil(Reader.ReadQuestLogMax(wow.new({ style = "classic" })))
  end)

  it("returns an empty log when no quest-log API exists", function()
    local api = wow.new({ style = "modern" })
    api.C_QuestLog = nil
    assert.same({}, Reader.ReadQuestLog(api))
  end)

  describe("talents", function()
    it("handles both GetTalentTabInfo layouts", function()
      assert.same({ 5, 0, 16 }, Reader.ReadTalentPoints(wow.new({ talentStyle = "classic" })))
      assert.same({ 5, 0, 16 }, Reader.ReadTalentPoints(wow.new({ talentStyle = "modern" })))
    end)

    it("returns nil without a talent API, leaving spec unknown", function()
      local api = wow.new()
      api.GetTalentTabInfo = nil
      assert.is_nil(Reader.ReadTalentPoints(api))
      assert.is_nil(Reader.Read(api).spec)
    end)

    it("lets a manual setting override detection", function()
      assert.equal("ARMS", Reader.Read(wow.new(), { specOverride = "ARMS" }).spec)
    end)
  end)

  describe("version detection", function()
    it("uses Forever's project id", function()
      assert.equal("forever", Reader.DetectVersion(wow.new({ projectIsForever = true, interface = 11508 })))
    end)

    it("falls back to the 16xxx interface range", function()
      local api = wow.new({ projectIsForever = false, interface = 16001 })
      api.WOW_PROJECT_CAMELOT = nil
      assert.equal("forever", Reader.DetectVersion(api))
    end)

    it("defaults to classic", function()
      assert.equal("classic", Reader.DetectVersion(wow.new({ projectIsForever = false, interface = 11508 })))
    end)
  end)

  describe("position", function()
    it("returns the map but no coordinates when the client hides them (instances)", function()
      local api = wow.new({ map = { id = 1581 } })
      local mapId, x, y = Reader.ReadPosition(api)
      assert.equal(1581, mapId)
      assert.is_nil(x)
      assert.is_nil(y)
    end)

    it("returns nothing without a map API", function()
      local api = wow.new()
      api.C_Map = nil
      assert.same({}, { Reader.ReadPosition(api) })
    end)
  end)
end)
