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
  questLogMax = "number", -- how many quests the log holds, when the client reports it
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

local function sortedNewKeys(before, after)
  local added = {}
  for id in pairs(after) do
    if before[id] == nil then
      added[#added + 1] = id
    end
  end
  table.sort(added)
  return added
end

---What changed between two snapshots of the same character. `old` may be nil (first read).
---Callers use it to tell a cheap progress update (objective counters, a little XP) from a change
---that invalidates planning (a level, a new completed quest, a quest accepted or dropped).
---@return table {first, level, spec, map, completedAdded, logAdded, logRemoved, xpGained}
---  xpGained is nil when it cannot be worked out (first read, or more than one level gained).
function Context.Diff(old, new)
  if not old then
    return { first = true, level = true, spec = true, map = true,
             completedAdded = {}, logAdded = {}, logRemoved = {}, xpGained = nil }
  end
  local xpGained
  if new.level == old.level then
    xpGained = new.xp - old.xp
  elseif new.level == old.level + 1 then
    xpGained = (old.xpMax - old.xp) + new.xp
  end
  return {
    first = false,
    level = new.level ~= old.level,
    spec = new.spec ~= old.spec,
    map = new.mapId ~= old.mapId,
    completedAdded = sortedNewKeys(old.completed, new.completed),
    logAdded = sortedNewKeys(old.questLog, new.questLog),
    logRemoved = sortedNewKeys(new.questLog, old.questLog),
    xpGained = xpGained,
  }
end

---True when a diff changes what is worth doing (as opposed to progress inside the current plan).
function Context.ChangesPlan(diff)
  return diff.first or diff.level or diff.spec or diff.map
    or #diff.completedAdded > 0 or #diff.logAdded > 0 or #diff.logRemoved > 0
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
