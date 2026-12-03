local addon = require("helpers.addon")

describe("Store", function()
  local LP, Store

  before_each(function()
    LP = addon.load()
    Store = LP.Store
  end)

  it("creates both saved tables at the current schema", function()
    local api = {}
    local account, char = Store.Init(api)
    assert.equal(Store.SCHEMA_VERSION, account.schema)
    assert.equal(Store.SCHEMA_VERSION, char.schema)
    assert.same({}, char.settings)
    assert.same({}, char.dumps)
  end)

  it("upgrades 0.4 data (schema 1) by dropping its route and keeping settings and dumps", function()
    local api = { LevelPathCharDB = { schema = 1, route = { steps = {} }, settings = { hidden = true },
                                      dumps = { { label = "x" } } } }
    local _, char = Store.Init(api)
    assert.equal(Store.SCHEMA_VERSION, char.schema)
    assert.is_nil(char.route)
    assert.is_true(char.settings.hidden)
    assert.equal(1, #char.dumps)
  end)

  it("treats data without a schema as schema 1", function()
    local _, char = Store.Init({ LevelPathCharDB = { route = { steps = {} } } })
    assert.is_nil(char.route)
  end)

  it("runs migrations once, in order", function()
    local calls = {}
    Store.SCHEMA_VERSION = 4
    Store.MIGRATIONS[3] = function(_, char) if char then calls[#calls + 1] = 3 end end
    Store.MIGRATIONS[4] = function(_, char) if char then calls[#calls + 1] = 4 end end
    local api = { LevelPathCharDB = { schema = 2 } }
    Store.Init(api)
    Store.Init(api)
    assert.same({ 3, 4 }, calls)
  end)

  it("resets data written by a newer LevelPath instead of misreading it", function()
    local _, char = Store.Init({ LevelPathCharDB = { schema = 99, route = "something new", settings = { x = 1 } } })
    assert.equal(Store.SCHEMA_VERSION, char.schema)
    assert.is_nil(char.route)
    assert.same({}, char.settings)
  end)

  it("repairs settings and dumps of the wrong type", function()
    local _, char = Store.Init({ LevelPathCharDB = { schema = Store.SCHEMA_VERSION, settings = "x", dumps = 3 } })
    assert.same({}, char.settings)
    assert.same({}, char.dumps)
    assert.is_nil(Store.GetSetting({ LevelPathCharDB = { settings = "x" } }, "hidden"))
  end)

  it("records XP per level per game version, ignoring junk", function()
    local api = {}
    Store.RecordXpMax(api, "forever", 26, 36400)
    Store.RecordXpMax(api, "forever", 27, 0)
    Store.RecordXpMax(api, "forever", "28", 100)
    Store.RecordXpMax(api, nil, 29, 100)
    assert.same({ [26] = 36400 }, Store.ObservedXpMax(api, "forever"))
    assert.same({}, Store.ObservedXpMax(api, "classic"))
    assert.same({}, Store.ObservedXpMax({ LevelPathDB = { xpMax = "x" } }, "forever"))
  end)

  it("keeps only the newest dumps, and clears them", function()
    local api = {}
    for i = 1, Store.MAX_DUMPS + 2 do
      Store.AddDump(api, { level = i }, "d" .. i)
    end
    local dumps = api.LevelPathCharDB.dumps
    assert.equal(Store.MAX_DUMPS, #dumps)
    assert.equal("d3", dumps[1].label)
    assert.equal(Store.MAX_DUMPS, Store.ClearDumps(api))
    assert.same({}, api.LevelPathCharDB.dumps)
  end)
end)
