-- PlayerContext: a plain-table snapshot of the character that the planner works from.
-- Built by Adapters/ContextReader.lua in game, or by hand in tests. Pure Lua: no WoW API.
local _, LP = ...

local Context = {}
LP.Context = Context

Context.REQUIRED = {
  version = "string", -- game-version profile id, e.g. "forever"
  faction = "string", -- "Horde" or "Alliance"
  raceId = "number",
  classToken = "string", -- e.g. "WARRIOR"
  classId = "number", -- e.g. 1 for warrior; quest class masks use bit (classId - 1)
  level = "number",
  xp = "number",
  xpMax = "number",
}

Context.OPTIONAL = {
  spec = "string",
  rested = "number",
  maxLevel = "number",
  mapId = "number",
  x = "number", -- 0..100, map percent
  y = "number",
  questLog = "table", -- [questId] = {complete = bool, objectives = {{done, need, finished}, ...}}
  completed = "table", -- [questId] = true
  completedKnown = "boolean", -- false when the client gave no completed-quest list
  capturedAt = "number",
}

---Check fields against the schema.
---@return boolean ok
---@return string[] errors
function Context.Validate(fields)
  local errors = {}
  if type(fields) ~= "table" then
    return false, { "context must be a table" }
  end
  for _, key in ipairs(LP.Util.SortedKeys(Context.REQUIRED)) do
    if type(fields[key]) ~= Context.REQUIRED[key] then
      errors[#errors + 1] = string.format("%s: expected %s, got %s", key, Context.REQUIRED[key], type(fields[key]))
    end
  end
  for _, key in ipairs(LP.Util.SortedKeys(Context.OPTIONAL)) do
    if fields[key] ~= nil and type(fields[key]) ~= Context.OPTIONAL[key] then
      errors[#errors + 1] = string.format("%s: expected %s, got %s", key, Context.OPTIONAL[key], type(fields[key]))
    end
  end
  if type(fields.raceId) == "number" and not LP.Races.Get(fields.raceId) then
    errors[#errors + 1] = "raceId: unknown race " .. fields.raceId
  end
  if type(fields.classId) == "number" and (fields.classId < 1 or fields.classId > 32) then
    errors[#errors + 1] = "classId: out of range " .. fields.classId
  end
  if type(fields.level) == "number" and fields.level < 1 then
    errors[#errors + 1] = "level: must be at least 1"
  end
  return #errors == 0, errors
end

---Build a context from raw fields, filling defaults and derived values. Raises on bad input.
function Context.New(fields)
  local ok, errors = Context.Validate(fields)
  if not ok then
    error("invalid PlayerContext: " .. table.concat(errors, "; "), 2)
  end
  local ctx = LP.Util.ShallowCopy(fields)
  ctx.rested = ctx.rested or 0
  ctx.questLog = ctx.questLog or {}
  ctx.completed = ctx.completed or {}
  if ctx.completedKnown == nil then
    ctx.completedKnown = true
  end
  -- Derived bit positions so the planner never needs race or class names.
  ctx.raceBit = LP.Races.Get(ctx.raceId).bit
  ctx.classBit = ctx.classId - 1
  return ctx
end

---One-line human-readable summary for chat output.
function Context.Summary(ctx)
  local race = LP.Races.Get(ctx.raceId)
  local inLog = LP.Util.Count(ctx.questLog)
  local done = LP.Util.Count(ctx.completed)
  return string.format("%s %s%s, level %d (%d/%d XP, %d rested), %d quests in log, %d completed [%s]",
    race and race.token or "?",
    ctx.classToken,
    ctx.spec and (" (" .. ctx.spec .. ")") or "",
    ctx.level, ctx.xp, ctx.xpMax, ctx.rested or 0,
    inLog, done, ctx.version)
end
