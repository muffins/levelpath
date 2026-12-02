-- SavedVariables access. `api` is _G in game (where the client restores LevelPathDB and
-- LevelPathCharDB before PLAYER_LOGIN) and a plain table in tests.
local _, LP = ...

local Store = {}
LP.Store = Store

Store.SCHEMA_VERSION = 1
Store.MAX_DUMPS = 10

---Create or upgrade the saved tables. Safe to call more than once.
function Store.Init(api)
  local account = api.LevelPathDB
  if type(account) ~= "table" then
    account = {}
    api.LevelPathDB = account
  end
  account.schema = account.schema or Store.SCHEMA_VERSION

  local char = api.LevelPathCharDB
  if type(char) ~= "table" then
    char = {}
    api.LevelPathCharDB = char
  end
  char.schema = char.schema or Store.SCHEMA_VERSION
  char.settings = char.settings or {}
  char.dumps = char.dumps or {}
  return account, char
end

function Store.GetSetting(api, key)
  local char = api.LevelPathCharDB
  return char and char.settings and char.settings[key]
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
