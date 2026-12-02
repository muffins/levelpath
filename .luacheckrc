-- luacheck configuration. The addon targets WoW's Lua 5.1.
std = "lua51"
max_line_length = 120
codes = true

-- Pure modules (Core, Model, Profiles, Planner) must not touch WoW globals at all; the
-- architecture guard test enforces that. Only the adapters and the bootstrap file read the
-- game API, and they receive it as an `api` table, so no WoW globals are declared here
-- except the ones the bootstrap file checks for at load time.
files["addon/LevelPath/LevelPath.lua"] = {
  read_globals = { "CreateFrame" },
}

-- SavedVariables live in the api table (_G in game), never as bare globals.

files["tests/lua"] = {
  std = "+busted",
  max_line_length = 140,
}
