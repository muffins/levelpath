-- Keeps the layering honest as the code grows:
--   * Core, Model, Profiles and Planner never touch the WoW API (only Adapters and the bootstrap do).
--   * Planner never mentions a specific class, faction or race; that knowledge lives in Profiles.
local addon = require("helpers.addon")

local PURE_DIRS = { "Core/", "Model/", "Profiles/", "Planner/" }

-- WoW API names (and patterns) that must not appear in pure modules.
local WOW_API_PATTERNS = {
  "%f[%w_]_G%f[^%w_]",
  "%f[%w_]C_%u%w*%.",
  "%f[%w_]Unit%u%w*%s*%(",
  "%f[%w_]CreateFrame%f[^%w_]",
  "%f[%w_]GetQuestLog%w*%f[^%w_]",
  "%f[%w_]GetNumQuestLog%w*%f[^%w_]",
  "%f[%w_]GetTalentTabInfo%f[^%w_]",
  "%f[%w_]GetXPExhaustion%f[^%w_]",
  "%f[%w_]GetBuildInfo%f[^%w_]",
  "%f[%w_]debugprofilestop%f[^%w_]",
  "%f[%w_]SlashCmdList%f[^%w_]",
  "%f[%w_]DEFAULT_CHAT_FRAME%f[^%w_]",
  "%f[%w_]LevelPathDB%f[^%w_]",
  "%f[%w_]LevelPathCharDB%f[^%w_]",
}

-- Specific classes, factions and races (case-insensitive, whole words).
local SPECIFIC_NAMES = {
  "warrior", "mage", "priest", "rogue", "druid", "hunter", "shaman", "paladin", "warlock",
  "horde", "alliance",
  "human", "orc", "dwarf", "nightelf", "night elf", "scourge", "undead", "tauren", "gnome", "troll", "skyborne",
  "arms", "fury", "protection",
}

---Remove comments and string literals so only code is checked.
local function codeOnly(source)
  source = source:gsub("%-%-%[(=*)%[.-%]%1%]", "") -- long comments
  source = source:gsub("%[(=*)%[.-%]%1%]", '""') -- long strings
  source = source:gsub("%-%-[^\n]*", "") -- line comments
  source = source:gsub('"[^"\n]*"', '""'):gsub("'[^'\n]*'", "''")
  return source
end

local function filesUnder(prefix)
  local out = {}
  for _, rel in ipairs(addon.luaFilesOnDisk()) do
    if rel:sub(1, #prefix) == prefix then
      out[#out + 1] = rel
    end
  end
  return out
end

describe("architecture guard", function()
  it("finds the files it is guarding", function()
    assert.is_true(#filesUnder("Planner/") > 0)
    assert.is_true(#filesUnder("Core/") > 0)
  end)

  for _, dir in ipairs(PURE_DIRS) do
    it(dir .. " never touches the WoW API", function()
      for _, rel in ipairs(filesUnder(dir)) do
        local code = codeOnly(addon.readFile(addon.ROOT .. rel))
        for _, pattern in ipairs(WOW_API_PATTERNS) do
          assert.is_nil(code:find(pattern), rel .. " uses WoW API matching " .. pattern)
        end
      end
    end)
  end

  it("Planner/ never names a specific class, faction, race or spec", function()
    for _, rel in ipairs(filesUnder("Planner/")) do
      local text = addon.readFile(addon.ROOT .. rel):lower()
      for _, name in ipairs(SPECIFIC_NAMES) do
        local pattern = "%f[%w]" .. name:gsub(" ", "%%s+") .. "%f[^%w]"
        assert.is_nil(text:find(pattern), rel .. " mentions '" .. name .. "'")
      end
    end
  end)

  it("the stripping helper removes comments and strings but keeps code", function()
    local code = codeOnly('local a = "UnitLevel(" -- UnitLevel(\nlocal b = UnitLevel("player")')
    local _, count = code:gsub("UnitLevel%(", "")
    assert.equal(1, count) -- only the real call survives
    assert.is_nil(code:find("player", 1, true))
  end)
end)
