-- The running addon: reads the character, loads the data, and decides how much work an update needs.
--
-- Two kinds of update:
--   * progress  (objective counters, XP ticks, walking): re-read the character and redraw the guide.
--     Cheap, so it runs a moment after every quest-log update.
--   * re-plan   (a level, a quest accepted, turned in or dropped, a new zone, /lp replan): also re-rank
--     zones in the background, which may lead the guide to build a new route.
-- Model/Context.lua's Diff tells the two apart.
local _, LP = ...

local App = {}
LP.App = App

-- Wait this long after the last relevant event before re-reading the character, so a burst of events
-- produces one refresh. Quest-log ticks while killing use the shorter delay so the guide keeps up.
App.REFRESH_DEBOUNCE_MS = 750
App.PROGRESS_DEBOUNCE_MS = 250

function App.Print(rt, message)
  rt.api.print("|cff33ccffLevelPath|r: " .. message)
end

---Fresh runtime state.
function App.New(api, bus, scheduler)
  return { api = api, bus = bus, scheduler = scheduler, sessionTurnedIn = {}, rescoreRequested = false }
end

---Re-read the character and publish it on the bus as LP_CONTEXT_UPDATED(ctx, reason, diff).
---@return table|nil ctx
function App.Refresh(rt, reason)
  local settings = { specOverride = LP.Store.GetSetting(rt.api, "specOverride") }
  local ok, ctx = pcall(LP.ContextReader.Read, rt.api, settings)
  if not ok then
    App.Print(rt, "could not read your character: " .. tostring(ctx))
    return nil
  end
  -- Quests turned in this session count as completed even if the client's list lags behind.
  for questId in pairs(rt.sessionTurnedIn) do
    ctx.completed[questId] = true
  end
  local diff = LP.Context.Diff(rt.ctx, ctx)
  rt.ctx = ctx
  rt.bus:Emit("LP_CONTEXT_UPDATED", ctx, reason, diff)
  return ctx
end

---Refresh once things go quiet.
function App.RefreshSoon(rt, reason, delayMs)
  rt.scheduler:Debounce("refresh", delayMs or App.REFRESH_DEBOUNCE_MS, function()
    App.Refresh(rt, reason)
  end)
end

---Load the data pack and measure zone geometry once. Returns the world or nil (reason in rt.worldError).
function App.EnsureWorld(rt, ctx)
  if rt.world then
    return rt.world
  end
  local pack, reason = LP.DataPack.Load(rt.api, ctx.faction)
  if not pack then
    rt.worldError = reason
    return nil
  end
  rt.worldError = nil
  rt.world = LP.World.New(pack, LP.Geometry.Measure(rt.api, pack.zones or {}))
  rt.world.towns = LP.Places.Towns(rt.api, pack.zones or {})
  return rt.world
end

function App.ProfilesFor(ctx)
  return {
    class = LP.Profiles.Resolve("class", ctx.classToken),
    version = LP.Profiles.Get("version", ctx.version) or LP.Profiles.Get("version", "classic"),
  }
end

---Rank zones in the background (spread over frames) and announce advice when it changes.
function App.PlanZones(rt, ctx)
  local world = App.EnsureWorld(rt, ctx)
  if not world then
    return false
  end
  rt.rescoreRequested = false
  local profiles = App.ProfilesFor(ctx)
  rt.scheduler:Run("zones", function(checkpoint)
    local ranking, byZone, skipped = LP.ZoneScorer.Rank(ctx, world, profiles, { checkpoint = checkpoint })
    return { ranking = ranking, byZone = byZone, skippedInLog = LP.ZoneScorer.SkippedInLog(ctx, skipped) }
  end, function(result)
    local currentZone = LP.World.ZoneForMap(world, ctx.mapId)
    local advice = LP.ZoneScorer.Advise(result.ranking, result.byZone, currentZone)
    rt.zones = { ranking = result.ranking, advice = advice, currentZone = currentZone, ctx = ctx,
                 skippedInLog = result.skippedInLog }
    -- Say once (per change) which quests in the log the route leaves out, so they are not a mystery.
    local skippedKey = table.concat(result.skippedInLog, ",")
    if skippedKey ~= (rt.lastSkippedKey or "") then
      rt.lastSkippedKey = skippedKey
      local line = LP.ZoneReport.SkippedLine(world, result.skippedInLog)
      if line then
        App.Print(rt, line)
      end
    end
    local key = LP.ZoneReport.AdviceKey(advice)
    if key ~= rt.lastAdviceKey then
      rt.lastAdviceKey = key
      local line = LP.ZoneReport.AdviceLine(advice, world)
      if line then
        App.Print(rt, line)
      end
    end
    rt.bus:Emit("LP_ZONES_UPDATED", rt.zones)
  end)
  return true
end

---Does this update change what is worth doing (re-rank zones), or is it progress within the plan?
function App.NeedsRescore(rt, diff)
  return rt.rescoreRequested or not rt.zones or LP.Context.ChangesPlan(diff)
end

---Handle a new context: redraw right away, re-plan in the background only when needed.
function App.OnContext(rt, ctx, _, diff)
  App.EnsureWorld(rt, ctx) -- load the data pack first, so the frame never flashes "no quest data"
  LP.Store.RecordXpMax(rt.api, ctx.version, ctx.level, ctx.xpMax)
  LP.Guide.Render(rt, ctx)
  -- XP alone is only progress, unless it has run well ahead of the route (a dungeon, a group).
  if not rt.rescoreRequested and LP.Guide.Drifted(rt, ctx) then
    LP.Guide.RequestReplan(rt)
  end
  if App.NeedsRescore(rt, diff) then
    App.PlanZones(rt, ctx)
  end
end
