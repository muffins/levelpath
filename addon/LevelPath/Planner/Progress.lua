-- Which step of a route is next, worked out fresh from the character's state each time. Nothing is
-- "ticked off" by hand except skips, so a crash, a /reload or a detour can never desync the route.
-- Pure Lua: no WoW API.
local _, LP = ...

local Progress = {}
LP.Progress = Progress

local K = LP.Route.KINDS

---Is this step already done (or skipped)?
---@param later boolean|nil true when a later step of the route is done (a GOTO is then done too)
function Progress.IsDone(step, ctx, world, skipped, later)
  if skipped and skipped[step.key] then
    return true
  end
  local q = step.quest
  if step.kind == K.ACCEPT then
    return ctx.completed[q] or ctx.questLog[q] ~= nil
  elseif step.kind == K.OBJECTIVE then
    local entry = ctx.questLog[q]
    return ctx.completed[q] or (entry ~= nil and entry.complete) or false
  elseif step.kind == K.TURNIN then
    return ctx.completed[q] or false
  elseif step.kind == K.GOTO then
    return later or LP.World.ZoneForMap(world, ctx.mapId) == step.zone
  elseif step.kind == K.GRIND then
    return ctx.level >= step.untilLevel
  end
  return false
end

---@return number|nil index of the first step not done; nil when the route is finished
---@return table done [index] = true for every finished step
function Progress.Current(steps, ctx, world, skipped)
  local done = {}
  local laterDone = false
  -- Walk backwards so a GOTO knows whether anything after it is already done.
  for i = #steps, 1, -1 do
    local isDone = Progress.IsDone(steps[i], ctx, world, skipped, laterDone)
    if isDone then
      done[i] = true
      if steps[i].kind ~= K.GOTO and steps[i].kind ~= K.GRIND then
        laterDone = true
      end
    end
  end
  for i = 1, #steps do
    if not done[i] then
      return i, done
    end
  end
  return nil, done
end

---The next `count` unfinished steps from the current one.
function Progress.Upcoming(steps, ctx, world, skipped, count)
  local current, done = Progress.Current(steps, ctx, world, skipped)
  local list = {}
  if not current then
    return list
  end
  for i = current, #steps do
    if not done[i] then
      list[#list + 1] = steps[i]
      if #list >= count then
        break
      end
    end
  end
  return list
end
