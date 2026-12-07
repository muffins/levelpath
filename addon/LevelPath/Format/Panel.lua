-- What the guide frame shows, worked out from a route and the live character. Pure: no WoW API, so
-- every display decision is unit-tested; UI/StepFrame.lua only draws the result.
--
--   heading      the current quest's title (or "Travel to ...", "Grind to level N")
--   instruction  what to do next and where, in plain words
--   section      the current stop, e.g. "At Barrens Giver (52, 31)" or "Objectives around (50, 45)"
--   lines        the stop's checklist, then what comes after it:
--                {text, state} with state "done" (struck through), "current" (highlighted),
--                "todo", or "next" (the following stops)
--
-- Done-ness always comes from the game state (Progress), never from what the frame showed, so the
-- guide moves on by itself as soon as a quest is accepted, completed or turned in.
local _, LP = ...

local Panel = {}
LP.Panel = Panel

Panel.MAX_LINES = 6
Panel.STATES = { DONE = "done", CURRENT = "current", TODO = "todo", NEXT = "next" }

local K = LP.Route.KINDS
local S = Panel.STATES
local STOP = LP.Route.STOP_KINDS

local function entityName(world, kind, id)
  local t = kind == "object" and world.objects or world.npcs
  local e = id and t[id]
  return e and e.name or nil
end

-- `places` (optional) gives the game's area names; see Format/StepFormat.lua.
local function label(world, ctx, point, places)
  return LP.StepFormat.Label(world, point, LP.World.ZoneForMap(world, ctx.mapId), places)
end

local function location(world, ctx, point, places)
  return LP.StepFormat.Location(world, point, LP.World.ZoneForMap(world, ctx.mapId), places)
end

---The step a town stop is named after: the first one with a known NPC or object.
local function stopNpcName(world, steps, stop)
  for i = stop.first, stop.last do
    local name = entityName(world, steps[i].targetKind, steps[i].targetId)
    if name then
      return name
    end
  end
  return nil
end

local function sectionTitle(world, ctx, steps, stop, places)
  if stop.kind == STOP.TOWN then
    local who = stopNpcName(world, steps, stop)
    return (who and ("At " .. who) or "Quest stop") .. label(world, ctx, stop.point, places)
  elseif stop.kind == STOP.FIELD then
    return "Objectives" .. (stop.point and location(world, ctx, stop.point, places) or " around the area")
  end
  return nil
end

---One line summing up a later stop: "Then: turn in 2, accept 1 at Barrens Giver (52, 31)".
local function stopSummary(world, ctx, steps, stop, done, places)
  if stop.kind == STOP.TOWN then
    local turnins, accepts = 0, 0
    for i = stop.first, stop.last do
      if not done[i] then
        if steps[i].kind == K.TURNIN then turnins = turnins + 1 end
        if steps[i].kind == K.ACCEPT then accepts = accepts + 1 end
      end
    end
    local who = stopNpcName(world, steps, stop)
    local parts = {}
    if turnins > 0 then parts[#parts + 1] = "turn in " .. turnins end
    if accepts > 0 then parts[#parts + 1] = "accept " .. accepts end
    return "Then: " .. table.concat(parts, ", ") .. (who and (" at " .. who) or "")
      .. label(world, ctx, stop.point, places)
  elseif stop.kind == STOP.FIELD then
    local names = {}
    for i = stop.first, stop.last do
      if not done[i] then
        names[#names + 1] = LP.StepFormat.Title(steps[i], world)
      end
    end
    return "Then: " .. table.concat(names, ", ")
  end
  return "Then: " .. LP.StepFormat.Title(steps[stop.first], world)
end

local function stopFinished(stop, done)
  for i = stop.first, stop.last do
    if not done[i] then
      return false
    end
  end
  return true
end

---Build the panel model for a route (route.stops is filled in when a saved route predates stops).
---@param maxLines number|nil
---@param places fun(point): string|nil optional area names from the game
---@return table {finished, heading, instruction, section, lines, current}
function Panel.Build(route, ctx, world, maxLines, places)
  maxLines = maxLines or Panel.MAX_LINES
  local steps = route.steps
  local stops = route.stops
  if not stops then
    stops = LP.Route.Group(world, steps)
    route.stops = stops
  end
  local currentIndex, done = LP.Progress.Current(steps, ctx, world, route.skipped)
  if not currentIndex then
    return { finished = true, heading = "Route finished", instruction = "Planning the next one...", lines = {} }
  end
  local current = steps[currentIndex]
  local stop = stops[current.stop] or { kind = "field", first = currentIndex, last = currentIndex }

  local lines = {}
  -- The current stop's checklist, keeping the current step in view when the stop is long.
  local first = math.max(stop.first, math.min(currentIndex - 2, stop.last - maxLines + 2))
  for i = first, stop.last do
    if #lines >= maxLines - 1 then
      break
    end
    local state = done[i] and S.DONE or (i == currentIndex and S.CURRENT or S.TODO)
    lines[#lines + 1] = { text = LP.StepFormat.Short(steps[i], world), state = state, key = steps[i].key }
  end
  -- Then the stops after it, one line each.
  for n = (current.stop or 0) + 1, #stops do
    if #lines >= maxLines then
      break
    end
    if not stopFinished(stops[n], done) then
      lines[#lines + 1] = { text = stopSummary(world, ctx, steps, stops[n], done, places), state = S.NEXT }
    end
  end

  return {
    finished = false,
    current = current,
    heading = LP.StepFormat.Title(current, world),
    instruction = LP.StepFormat.Instruction(current, ctx, world, places),
    section = sectionTitle(world, ctx, steps, stop, places),
    lines = lines,
  }
end
