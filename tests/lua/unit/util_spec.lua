local addon = require("helpers.addon")

describe("Util", function()
  local Util

  before_each(function()
    Util = addon.load().Util
  end)

  describe("HasBit", function()
    it("reads low bits", function()
      assert.is_true(Util.HasBit(32, 5)) -- Tauren
      assert.is_false(Util.HasBit(32, 4))
      assert.is_true(Util.HasBit(178, 1)) -- classic all-Horde mask contains Orc
    end)

    it("reads bits above 32 exactly, where WoW's 32-bit bit library would fail", function()
      -- Real Forever mask from QuestieDB quest 867: all classic Horde races + Skyborne Horde (bit 33).
      local mask = 8589934770
      assert.is_true(Util.HasBit(mask, 33))
      assert.is_false(Util.HasBit(mask, 32))
      assert.is_true(Util.HasBit(mask, 5))
      assert.is_false(Util.HasBit(mask, 0))
    end)

    it("treats nil, zero and negative masks as having no bits", function()
      assert.is_false(Util.HasBit(nil, 0))
      assert.is_false(Util.HasBit(0, 0))
      assert.is_false(Util.HasBit(-1, 0))
    end)

    it("rejects bit indexes it cannot represent exactly", function()
      assert.has_error(function() Util.HasBit(1, 53) end)
      assert.has_error(function() Util.HasBit(1, -1) end)
      assert.has_error(function() Util.HasBit(1, 1.5) end)
    end)
  end)

  describe("MaskAllows", function()
    it("treats 0 and nil as no restriction", function()
      assert.is_true(Util.MaskAllows(nil, 5))
      assert.is_true(Util.MaskAllows(0, 33))
    end)

    it("checks the bit otherwise", function()
      assert.is_true(Util.MaskAllows(178, 5))
      assert.is_false(Util.MaskAllows(77, 5)) -- classic all-Alliance mask
    end)
  end)

  describe("Merge", function()
    it("merges nested tables without modifying the inputs", function()
      local base = { a = 1, nested = { x = 1, y = 2 } }
      local override = { b = 2, nested = { y = 3 } }
      local merged = Util.Merge(base, override)
      assert.same({ a = 1, b = 2, nested = { x = 1, y = 3 } }, merged)
      assert.same({ a = 1, nested = { x = 1, y = 2 } }, base)
      merged.nested.x = 99
      assert.equal(1, base.nested.x)
    end)
  end)

  it("SortedKeys orders numbers before strings", function()
    assert.same({ 1, 2, 10, "a", "b" }, Util.SortedKeys({ b = 1, [10] = 1, a = 1, [2] = 1, [1] = 1 }))
  end)

  it("Clamp, Count, ToSet and ShallowCopy behave", function()
    assert.equal(5, Util.Clamp(1, 5, 10))
    assert.equal(10, Util.Clamp(11, 5, 10))
    assert.equal(7, Util.Clamp(7, 5, 10))
    assert.equal(3, Util.Count({ a = 1, b = 2, [1] = 3 }))
    assert.same({ [4] = true, [9] = true }, Util.ToSet({ 4, 9 }))
    local t = { a = {} }
    assert.equal(t.a, Util.ShallowCopy(t).a)
  end)
end)
