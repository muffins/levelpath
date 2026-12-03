local addon = require("helpers.addon")

describe("LevelPath.toc", function()
  it("targets the WoW Forever interface version", function()
    -- 16001 matches Questie_Forever.toc (Questie e91f9c36).
    assert.equal("16001", addon.tocDirectives().Interface)
  end)

  it("declares the saved variables the Store uses", function()
    local d = addon.tocDirectives()
    assert.equal("LevelPathDB", d.SavedVariables)
    assert.equal("LevelPathCharDB", d.SavedVariablesPerCharacter)
  end)

  it("lists only files that exist, and every Lua file on disk", function()
    local listed = {}
    for _, rel in ipairs(addon.tocFiles()) do
      listed[rel] = true
      local handle = io.open(addon.ROOT .. rel, "r")
      assert.is_not_nil(handle, "listed in .toc but missing: " .. rel)
      handle:close()
    end
    for _, rel in ipairs(addon.luaFilesOnDisk()) do
      assert.is_true(listed[rel] == true, "on disk but not in .toc: " .. rel)
    end
  end)

  it("loads the bootstrap file last", function()
    local files = addon.tocFiles()
    assert.equal("LevelPath.lua", files[#files])
  end)
end)

describe("version", function()
  it("matches between the .toc and the code", function()
    assert.equal(addon.tocDirectives().Version, addon.load().version)
  end)
end)
