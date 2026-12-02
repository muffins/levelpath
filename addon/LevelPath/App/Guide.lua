-- Glue between planning and the screen: decides when to build a new route, works out progress from
-- the live character after every refresh, and drives the step frame, waypoint and arrow.
local _, LP = ...

local Guide = {}
LP.Guide = Guide

Guide.ARROW_INTERVAL_MS = 100

function Guide.Init(rt)
  rt.guide = {
    replanRequested = false,
    waypoint = LP.Waypoint.New(rt.api),
    lastArrowMs = nil,
    current = nil,
    usingTomTom = false,
  }
end

---Bring back the route saved before a /reload or logout.
function Guide.Restore(rt)
  local char = rt.api.LevelPathCharDB
  if char and type(char.route) == "table" and type(char.route.steps) == "table" then
    rt.route = char.route
    rt.route.skipped = rt.route.skipped or {}
  end
end

local function save(rt)
  local _, char = LP.Store.Init(rt.api)
  char.route = rt.route
end

---Should a new route be built? (No route, asked to, levelled up, finished, or the advice moved on.)
function Guide.NeedsReplan(rt, ctx, zones)
  local route = rt.route
  if not route or rt.guide.replanRequested then
    return true
  end
  if route.level ~= ctx.level then
    return true
  end
  if not LP.Progress.Current(route.steps, ctx, rt.world, route.skipped) then
    return true
  end
  local advice = zones and zones.advice
  if advice and advice.action == "move" and advice.best.zone ~= route.zone then
    return true
  end
  return false
end

---Which zone to route in, and its score: the advised zone when moving, else the current zone if it
---has anything to do, else the best zone.
function Guide.Target(zones)
  local advice = zones.advice
  if advice and advice.action == "move" and advice.best then
    return advice.best.zone, advice.best
  end
  for _, score in ipairs(zones.ranking) do
    if score.zone == zones.currentZone then
      return score.zone, score
    end
  end
  local best = zones.ranking[1]
  return best and best.zone or nil, best
end

---Build a new route in the background.
function Guide.Plan(rt, ctx, zones)
  local world = rt.world
  local target, score = Guide.Target(zones)
  rt.guide.replanRequested = false
  if not target then
    rt.route = nil
    save(rt)
    Guide.Render(rt, ctx)
    return false
  end
  local advice = zones.advice
  local moving = advice and advice.action == "move" and advice.best and advice.best.zone == target
  local input = {
    currentZone = zones.currentZone,
    targetZone = target,
    quests = score.quests,
    finishFirst = moving and advice.finishFirst or {},
    start = LP.ZoneScorer.PlayerPoint(ctx, world),
    grindRate = score.grindRate,
    grindPoint = score.grindPoint,
    hub = score.hub,
  }
  local profiles = LP.ProfilesFor(ctx)
  rt.scheduler:Run("route", function(checkpoint)
    return LP.Route.Build(ctx, world, profiles, input, { checkpoint = checkpoint })
  end, function(plan)
    plan.skipped = {}
    rt.route = plan
    save(rt)
    rt.bus:Emit("LP_ROUTE_UPDATED", plan)
    Guide.Render(rt, rt.ctx or ctx)
  end)
  return true
end

---Called when zone planning finishes.
function Guide.OnZones(rt, zones)
  local ctx = rt.ctx
  if Guide.NeedsReplan(rt, ctx, zones) then
    Guide.Plan(rt, ctx, zones)
  else
    Guide.Render(rt, ctx)
  end
end

---The step frame, created on first use unless the player hid it.
function Guide.View(rt)
  if rt.view then
    return rt.view
  end
  local api = rt.api
  local saved = LP.Store.GetSetting(api, "frame")
  rt.view = LP.StepFrame.Create(api, {
    onSkip = function() Guide.Skip(rt) end,
    onReplan = function() Guide.Replan(rt) end,
    onMoved = function(point, relativePoint, x, y)
      LP.Store.SetSetting(api, "frame", { point = point, relativePoint = relativePoint, x = x, y = y })
    end,
  }, saved)
  if LP.Store.GetSetting(api, "hidden") then
    rt.view:Hide()
  end
  return rt.view
end

local function statusLine(rt, ctx)
  local text = "Level " .. ctx.level
  local route, zones = rt.route, rt.zones
  if route and zones then
    for _, score in ipairs(zones.ranking) do
      if score.zone == route.zone then
        text = text .. " | ~" .. LP.ZoneReport.Short(score.effectiveRate) .. " XP/hour in "
          .. LP.World.ZoneName(rt.world, route.zone)
        break
      end
    end
  end
  return text
end

---Show the current progress (cheap; runs after every refresh).
function Guide.Render(rt, ctx)
  if not ctx then
    return
  end
  local view = Guide.View(rt)
  local world = rt.world
  if not world then
    view:SetSteps("No quest data: install " .. LP.DataPack.Name(ctx.faction) .. " (see README).", {})
    view:SetStatus("Level " .. ctx.level)
    view:SetAdvice(nil)
    view:SetArrow(nil)
    rt.guide.current = nil
    return
  end
  if not rt.route then
    view:SetSteps("Planning your route...", {})
    view:SetStatus(statusLine(rt, ctx))
    rt.guide.current = nil
    return
  end
  local route = rt.route
  local upcoming = LP.Progress.Upcoming(route.steps, ctx, world, route.skipped, 1 + LP.StepFrame.UPCOMING)
  local current = upcoming[1]
  rt.guide.current = current
  local rest = {}
  for i = 2, #upcoming do
    rest[#rest + 1] = LP.StepFormat.Text(upcoming[i], ctx, world)
  end
  local currentText = current and LP.StepFormat.Text(current, ctx, world) or "Route finished; planning the next one..."
  view:SetSteps(currentText, rest)
  view:SetStatus(statusLine(rt, ctx))
  view:SetAdvice(rt.zones and LP.ZoneReport.AdviceLine(rt.zones.advice, world) or nil)

  rt.guide.usingTomTom = current and current.point and rt.guide.waypoint:Set(world, current.point, currentText) or false
  if not rt.guide.usingTomTom then
    rt.guide.waypoint:Clear()
  end
  if rt.guide.usingTomTom or not (current and current.point) then
    view:SetArrow(nil)
  end
end

---Skip the current step. Returns the skipped step, or nil.
function Guide.Skip(rt)
  local current = rt.guide.current
  if not (rt.route and current) then
    return nil
  end
  rt.route.skipped[current.key] = true
  save(rt)
  Guide.Render(rt, rt.ctx)
  return current
end

function Guide.Replan(rt)
  rt.guide.replanRequested = true
  LP.Refresh("replan")
end

---Per-frame update of the built-in arrow (throttled). Not used while TomTom shows the waypoint.
function Guide.Tick(rt)
  local view, current, world = rt.view, rt.guide.current, rt.world
  if not (view and world and current and current.point) or rt.guide.usingTomTom or not view:IsShown() then
    return
  end
  local now = rt.api.debugprofilestop()
  if rt.guide.lastArrowMs and now - rt.guide.lastArrowMs < Guide.ARROW_INTERVAL_MS then
    return
  end
  rt.guide.lastArrowMs = now
  local mapId, x, y = LP.ContextReader.ReadPosition(rt.api)
  local zone = LP.World.ZoneForMap(world, mapId)
  if not zone or not x then
    view:SetArrow(nil)
    return
  end
  local facing = rt.api.GetPlayerFacing and rt.api.GetPlayerFacing() or nil
  local turn, yards = LP.ArrowMath.Relative(world, { zone = zone, x = x, y = y }, current.point, facing)
  view:SetArrow(turn, yards)
end
