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

  it("summarizes for chat", function()
    local ctx = Context.New(fields({ spec = "PROTECTION", rested = 4000, completed = { [1] = true, [2] = true } }))
    assert.equal("Tauren WARRIOR (PROTECTION), level 26 (8120/19800 XP, 4000 rested), 0 quests in log, "
      .. "2 completed [forever]", Context.Summary(ctx))
  end)
end)
