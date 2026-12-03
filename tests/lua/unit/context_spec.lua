local addon = require("helpers.addon")

describe("PlayerContext", function()
  local LP, Context

  local function fields(overrides)
    local f = {
      version = "forever", faction = "Horde", raceId = 6, classToken = "WARRIOR", classId = 1,
      level = 26, xp = 8120, xpMax = 19800,
    }
    for k, v in pairs(overrides or {}) do f[k] = v end
    return f
  end

  before_each(function()
    LP = addon.load()
    Context = LP.Context
  end)

  it("fills defaults and derives bit positions", function()
    local ctx = Context.New(fields())
    assert.equal(0, ctx.rested)
    assert.same({}, ctx.questLog)
    assert.same({}, ctx.completed)
    assert.is_true(ctx.completedKnown)
    assert.equal(5, ctx.raceBit) -- Tauren
    assert.equal(0, ctx.classBit) -- Warrior
  end)

  it("derives Skyborne's high race bit", function()
    assert.equal(33, Context.New(fields({ raceId = 96 })).raceBit)
  end)

  it("does not modify the input table", function()
    local f = fields()
    Context.New(f)
    assert.is_nil(f.raceBit)
  end)

  it("reports every missing or mistyped field", function()
    local ok, errors = Context.Validate(fields({ level = "26", faction = false, rested = "x" }))
    assert.is_false(ok)
    local joined = table.concat(errors, "\n")
    assert.matches("level", joined)
    assert.matches("faction", joined)
    assert.matches("rested", joined)
  end)

  it("rejects unknown races, bad class ids and level 0", function()
    assert.is_false((Context.Validate(fields({ raceId = 42 }))))
    assert.is_false((Context.Validate(fields({ classId = 0 }))))
    assert.is_false((Context.Validate(fields({ level = 0 }))))
    assert.has_error(function() Context.New(fields({ raceId = 42 })) end)
  end)

  describe("Diff", function()
    local function snapshot(overrides)
      return Context.New(fields(overrides))
    end

    it("treats the first read as a change to everything", function()
      local d = Context.Diff(nil, snapshot())
      assert.is_true(d.first)
      assert.is_true(Context.ChangesPlan(d))
      assert.is_nil(d.xpGained)
    end)

    it("sees objective progress and XP as progress, not a plan change", function()
      local log = { [5] = { complete = false, objectives = { { done = 1, need = 8 } } } }
      local later = { [5] = { complete = false, objectives = { { done = 2, need = 8 } } } }
      local d = Context.Diff(snapshot({ questLog = log }), snapshot({ questLog = later, xp = 8200 }))
      assert.is_false(Context.ChangesPlan(d))
      assert.equal(80, d.xpGained)
    end)

    it("lists completed, accepted and dropped quests, sorted", function()
      local d = Context.Diff(
        snapshot({ completed = { [1] = true }, questLog = { [10] = {}, [11] = {} } }),
        snapshot({ completed = { [1] = true, [3] = true, [2] = true }, questLog = { [11] = {}, [12] = {} } }))
      assert.same({ 2, 3 }, d.completedAdded)
      assert.same({ 12 }, d.logAdded)
      assert.same({ 10 }, d.logRemoved)
      assert.is_true(Context.ChangesPlan(d))
    end)

    it("works out XP across one level-up, and flags level, spec and map changes", function()
      local d = Context.Diff(snapshot({ xp = 19000 }), snapshot({ level = 27, xp = 500, xpMax = 21000 }))
      assert.is_true(d.level)
      assert.equal(800 + 500, d.xpGained)
      assert.is_nil(Context.Diff(snapshot(), snapshot({ level = 28 })).xpGained)
      assert.is_true(Context.Diff(snapshot(), snapshot({ spec = "ARMS" })).spec)
      assert.is_true(Context.ChangesPlan(Context.Diff(snapshot({ mapId = 1 }), snapshot({ mapId = 2 }))))
    end)
  end)

  it("summarizes for chat", function()
    local ctx = Context.New(fields({ spec = "PROTECTION", rested = 4000, completed = { [1] = true, [2] = true } }))
    assert.equal("Tauren WARRIOR (PROTECTION), level 26 (8120/19800 XP, 4000 rested), 0 quests in log, "
      .. "2 completed [forever]", Context.Summary(ctx))
  end)
end)
