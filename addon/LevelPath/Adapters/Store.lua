-- SavedVariables access. `api` is _G in game (where the client restores LevelPathDB and
-- LevelPathCharDB before PLAYER_LOGIN) and a plain table in tests.
--
-- Saved tables carry a schema number. When the format changes, bump SCHEMA_VERSION and add a step
-- to MIGRATIONS that upgrades a table from the previous version; Init runs every step the saved data
-- is missing, in order. Data from a newer LevelPath (a downgrade) is reset rather than misread.
local _, LP = ...

local Store = {}
LP.Store = Store

Store.SCHEMA_VERSION = 2
Store.MAX_DUMPS = 10

---MIGRATIONS[n](account, char) upgrades saved data from schema n - 1 to n. Either table may be nil.
Store.MIGRATIONS = {
  -- 2: routes now carry the data pack they were built from and their stops. Routes saved by 0.4 have
  -- neither, so drop them; a new one is planned at login.
  [2] = function(_, char)
    if char then
      char.route = nil
    end
  end,
}

local function migrate(tbl, kind)
  local from = tonumber(tbl.schema) or 1
  if from > Store.SCHEMA_VERSION then
    -- Written by a newer LevelPath: keep only what every version understands.
    for key in pairs(tbl) do
      tbl[key] = nil
    end
    from = Store.SCHEMA_VERSION
  end
  for version = from + 1, Store.SCHEMA_VERSION do
    local step = Store.MIGRATIONS[version]
    if step then
      if kind == "account" then step(tbl, nil) else step(nil, tbl) end
    end
  end
  tbl.schema = Store.SCHEMA_VERSION
end

---Create or upgrade the saved tables. Safe to call more than once.
function Store.Init(api)
  local account = api.LevelPathDB
  if type(account) ~= "table" then
    account = { schema = Store.SCHEMA_VERSION }
    api.LevelPathDB = account
  end
  migrate(account, "account")

  local char = api.LevelPathCharDB
  if type(char) ~= "table" then
    char = { schema = Store.SCHEMA_VERSION }
    api.LevelPathCharDB = char
  end
  migrate(char, "char")
  if type(char.settings) ~= "table" then
    char.settings = {}
  end
  if type(char.dumps) ~= "table" then
    char.dumps = {}
  end
  return account, char
end

function Store.GetSetting(api, key)
  local char = api.LevelPathCharDB
  return type(char) == "table" and type(char.settings) == "table" and char.settings[key] or nil
end

function Store.SetSetting(api, key, value)
  local _, char = Store.Init(api)
  char.settings[key] = value
end

---Save a context for offline tests (`/lp dump`). Keeps the most recent MAX_DUMPS.
---@return integer number of dumps stored
function Store.AddDump(api, ctx, label)
  local _, char = Store.Init(api)
  local dumps = char.dumps
  dumps[#dumps + 1] = { label = label, context = ctx }
  while #dumps > Store.MAX_DUMPS do
    table.remove(dumps, 1)
  end
  return #dumps
end

---Forget every saved dump. Returns how many were removed.
function Store.ClearDumps(api)
  local _, char = Store.Init(api)
  local n = #char.dumps
  char.dumps = {}
  return n
end
