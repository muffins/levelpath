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

---Bring back the route saved before a /reload or logout, if it is still well formed. Whether it was
---built from the data pack that is loaded now is checked once the pack is loaded (NeedsReplan).
function Guide.Restore(rt)
  local char = rt.api.LevelPathCharDB
  local route = type(char) == "table" and char.route or nil
  if route == nil then
    return
  end
  local ok, reason = LP.Route.IsWellFormed(route)
  if not ok then
    LP.App.Print(rt, "the saved route was unreadable (" .. tostring(reason) .. "); planning a new one.")
    char.route = nil
    return
  end
  rt.route = route
  rt.route.skipped = rt.route.skipped or {}
end

local function save(rt)
  local _, char = LP.Store.Init(rt.api)
  char.route = rt.route
end

-- Re-plan when the character is this far (in levels' worth of XP) ahead of what the route expected
-- at its current step: XP from a dungeon or a group makes quests grayer and opens new ones.
Guide.DRIFT_LEVELS = 0.5

---Is the character well ahead of the route's prediction? Never while in an instance or on an
---unknown map (the check happens on the way out, when the loading screen refreshes the context).
---@return boolean drifted, number|nil ahead XP ahead of the plan
function Guide.Drifted(rt, ctx)
  local route, world = rt.route, rt.world
  if not (route and world and ctx and route.expect) then
    return false, nil
  end
  if not LP.World.ZoneForMap(world, ctx.mapId) then
    return false, nil
  end
  local xpFor = LP.Simulator.XpFor(ctx, LP.App.ProfilesFor(ctx), LP.Store.ObservedXpMax(rt.api, ctx.version))
  local current = LP.Progress.Current(route.steps, ctx, world, route.skipped)
  local ahead = LP.Simulator.Ahead(route, ctx, xpFor, current)
  local level = xpFor(ctx.level)
  if not (ahead and level) then
    return false, ahead
  end
  return ahead > Guide.DRIFT_LEVELS * level, ahead
end

---Should a new route be built? (No route, asked to, built from other data, drifted from its XP
---prediction or past the levels it planned for, finished, or the advice moved on.)
function Guide.NeedsReplan(rt, ctx, zones)
  local route = rt.route
  if not route or rt.guide.replanRequested then
    return true
  end
  if rt.world and route.pack ~= LP.World.PackId(rt.world) then
    return true
  end
  if route.expect then
    -- Levelling up along the plan is expected; only drifting from it, or outgrowing it, is not.
    if ctx.level < route.level or ctx.level > (route.untilLevel or route.level) or Guide.Drifted(rt, ctx) then
      return true
    end
  elseif route.level ~= ctx.level then
    return true -- a route from before the simulator: plan again after every level, as before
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
  local profiles = LP.App.ProfilesFor(ctx)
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
    logCap = ctx.questLogMax or profiles.version.questLogSize,
    observedXp = LP.Store.ObservedXpMax(rt.api, ctx.version),
  }
  rt.scheduler:Run("route", function(checkpoint)
    return LP.Route.Build(ctx, world, profiles, input, { checkpoint = checkpoint })
  end, function(plan)
    plan.skipped = {}
    plan.pack = LP.World.PackId(world)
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
    onMinimize = function(minimized)
      LP.Store.SetSetting(api, "minimized", minimized or nil)
    end,
  }, type(saved) == "table" and saved or nil, LP.Store.GetSetting(api, "minimized"))
  if LP.Store.GetSetting(api, "hidden") then
    rt.view:Hide()
  end
  return rt.view
end

---Area names from the game for step text, remembered per spot (only names found are kept, so a spot
---explored later gets its name then).
function Guide.Places(rt)
  rt.guide.areaNames = rt.guide.areaNames or {}
  local cache = rt.guide.areaNames
  return function(point)
    local key = point.zone .. ":" .. math.floor(point.x) .. ":" .. math.floor(point.y)
    local name = cache[key]
    if name == nil and rt.world then
      name = LP.Places.AreaAt(rt.api, rt.world, point)
      cache[key] = name
    end
    return name
  end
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
    view:SetMessage("No quest data", "Install " .. LP.DataPack.Name(ctx.faction) .. " (see README).")
    view:SetStatus("Level " .. ctx.level)
    view:SetAdvice(nil)
    view:SetArrow(nil)
    rt.guide.current = nil
    return
  end
  if not rt.route then
    view:SetMessage("Planning your route...", "")
    view:SetStatus(statusLine(rt, ctx))
    rt.guide.current = nil
    return
  end
  local places = Guide.Places(rt)
  local model = LP.Panel.Build(rt.route, ctx, world, nil, places)
  local current = model.current
  rt.guide.current = current
  view:SetPanel(model)
  view:SetStatus(statusLine(rt, ctx))
  view:SetAdvice(rt.zones and LP.ZoneReport.AdviceLine(rt.zones.advice, world) or nil)

  local title = current and LP.StepFormat.Text(current, ctx, world, places) or nil
  rt.guide.usingTomTom = current and current.point and rt.guide.waypoint:Set(world, current.point, title) or false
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

---Ask for a new route. The runtime re-reads the character and re-ranks zones, then OnZones plans.
function Guide.Replan(rt)
  rt.guide.replanRequested = true
  rt.bus:Emit("LP_REPLAN_REQUESTED")
end

---Re-plan with the context just read (no second read): flag it, and re-rank zones on this update.
function Guide.RequestReplan(rt)
  rt.guide.replanRequested = true
  rt.rescoreRequested = true
end

---Per-frame update of the built-in arrow (throttled), also while the frame is minimized. Not used
---while TomTom shows the waypoint.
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
