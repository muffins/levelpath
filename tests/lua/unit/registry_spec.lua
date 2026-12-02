local addon = require("helpers.addon")

describe("Profile registry", function()
  local LP, Registry

  before_each(function()
    LP = addon.load()
    Registry = LP.Profiles
  end)

  local function validClass(id)
    return LP.ClassBase.Make(id, { specs = { "A", "B" } })
  end

  it("registers the built-in profiles", function()
    assert.is_table(Registry.Get("class", "_BASE"))
    assert.is_table(Registry.Get("class", "WARRIOR"))
    assert.is_table(Registry.Get("faction", "Horde"))
    assert.is_table(Registry.Get("version", "classic"))
    assert.is_table(Registry.Get("version", "forever"))
  end)

  it("rejects a profile missing a contract function, naming the field", function()
    local profile = validClass("MAGE")
    profile.killSeconds = nil
    local ok, errors = Registry.Validate("class", profile)
    assert.is_false(ok)
    assert.matches("killSeconds", errors[1])
    assert.has_error(function() Registry.Register("class", profile) end)
  end)

  it("rejects wrong field types and unknown kinds", function()
    local ok = Registry.Validate("faction", { id = "Horde", raceIds = "nope", friendlyToken = "H" })
    assert.is_false(ok)
    assert.is_false((Registry.Validate("pet", {})))
    assert.is_false((Registry.Validate("class", "not a table")))
  end)

  it("rejects duplicate ids", function()
    assert.has_error(function() Registry.Register("class", validClass("WARRIOR")) end)
  end)

  it("accepts and returns a new valid profile", function()
    Registry.Register("class", validClass("MAGE"))
    assert.equal("MAGE", Registry.Get("class", "MAGE").id)
  end)

  it("falls back to the generic class profile for classes without one", function()
    assert.equal("_BASE", Registry.Resolve("class", "PRIEST").id)
    assert.equal("WARRIOR", Registry.Resolve("class", "WARRIOR").id)
    assert.has_error(function() Registry.Resolve("faction", "Scourge") end)
  end)

  it("lists profiles sorted by id", function()
    local ids = {}
    for _, p in ipairs(Registry.All("version")) do ids[#ids + 1] = p.id end
    assert.same({ "classic", "forever" }, ids)
  end)

  describe("DetectSpec", function()
    local warrior
    before_each(function() warrior = Registry.Get("class", "WARRIOR") end)

    it("picks the tab with the most points", function()
      assert.equal("PROTECTION", Registry.DetectSpec(warrior, { 5, 0, 16 }))
      assert.equal("ARMS", Registry.DetectSpec(warrior, { 20, 1, 0 }))
    end)

    it("returns nil for no points, ties, or no data", function()
      assert.is_nil(Registry.DetectSpec(warrior, { 0, 0, 0 }))
      assert.is_nil(Registry.DetectSpec(warrior, { 10, 10, 1 }))
      assert.is_nil(Registry.DetectSpec(warrior, nil))
    end)
  end)
end)
