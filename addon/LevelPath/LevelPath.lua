-- Bootstrap: wires the pure modules to the game. Kept thin; LP.Boot(api) is what tests drive.
local _, LP = ...

local GAME_EVENTS = {
  "PLAYER_LOGIN",
  "PLAYER_LEVEL_UP",
  "QUEST_TURNED_IN",
  "QUEST_ACCEPTED",
  "QUEST_REMOVED",
  "ZONE_CHANGED_NEW_AREA",
}

-- Wait this long after the last relevant event before re-reading the character, so a burst of
-- quest-log events produces one refresh.
LP.REFRESH_DEBOUNCE_MS = 750

local SPEC_ALIASES = {
  arms = "ARMS", fury = "FURY", prot = "PROTECTION", protection = "PROTECTION",
}

local function out(api, message)
  api.print("|cff33ccffLevelPath|r: " .. message)
end

---Re-read the character and publish the new context on the bus.
function LP.Refresh(reason)
  local rt = LP.runtime
  local settings = { specOverride = LP.Store.GetSetting(rt.api, "specOverride") }
  local ok, result = pcall(LP.ContextReader.Read, rt.api, settings)
  if not ok then
    out(rt.api, "could not read your character: " .. tostring(result))
    return nil
  end
  -- Quests turned in this session count as completed even if the client's list lags behind.
  for questId in pairs(rt.sessionTurnedIn or {}) do
    result.completed[questId] = true
  end
  rt.ctx = result
  rt.bus:Emit("LP_CONTEXT_UPDATED", result, reason)
  return result
end

---Load the data pack and measure zone geometry once. Returns the world or nil (reason in rt.worldError).
function LP.EnsureWorld(ctx)
  local rt = LP.runtime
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
  return rt.world
end

function LP.ProfilesFor(ctx)
  return {
    class = LP.Profiles.Resolve("class", ctx.classToken),
    version = LP.Profiles.Get("version", ctx.version) or LP.Profiles.Get("version", "classic"),
  }
end

---Rank zones in the background (spread over frames) and announce advice when it changes.
function LP.PlanZones(ctx)
  local rt = LP.runtime
  local world = LP.EnsureWorld(ctx)
  if not world then
    return false
  end
  local profiles = LP.ProfilesFor(ctx)
  rt.scheduler:Run("zones", function(checkpoint)
    local ranking, byZone = LP.ZoneScorer.Rank(ctx, world, profiles, { checkpoint = checkpoint })
    return { ranking = ranking, byZone = byZone }
  end, function(result)
    local currentZone = LP.World.ZoneForMap(world, ctx.mapId)
    local advice = LP.ZoneScorer.Advise(result.ranking, result.byZone, currentZone)
    rt.zones = { ranking = result.ranking, advice = advice, currentZone = currentZone, ctx = ctx }
    local key = LP.ZoneReport.AdviceKey(advice)
    if key ~= rt.lastAdviceKey then
      rt.lastAdviceKey = key
      local line = LP.ZoneReport.AdviceLine(advice, world)
      if line then
        out(rt.api, line)
      end
    end
    rt.bus:Emit("LP_ZONES_UPDATED", rt.zones)
    LP.Guide.OnZones(rt, rt.zones)
  end)
  return true
end

local function printZones(api)
  local rt = LP.runtime
  if rt.worldError then
    out(api, "no quest data: " .. LP.DataPack.Name(rt.ctx and rt.ctx.faction or "?") .. " could not be loaded ("
      .. rt.worldError .. "). Build it with the pipeline and deploy it.")
    return
  end
  if not rt.zones then
    out(api, "still planning; try again in a moment.")
    return
  end
  out(api, "best zones for you right now:")
  for _, line in ipairs(LP.ZoneReport.Lines(rt.zones.ranking, rt.world, rt.zones.currentZone, 5)) do
    api.print("  " .. line)
  end
  local advice = LP.ZoneReport.AdviceLine(rt.zones.advice, rt.world)
  if advice then
    api.print("  " .. advice)
  end
end

local function printRoute(api)
  local rt = LP.runtime
  if not (rt.route and rt.world and rt.ctx) then
    out(api, "no route yet.")
    return
  end
  local steps = LP.Progress.Upcoming(rt.route.steps, rt.ctx, rt.world, rt.route.skipped, 6)
  if #steps == 0 then
    out(api, "route finished; a new one is being planned.")
    return
  end
  out(api, "next steps in " .. LP.World.ZoneName(rt.world, rt.route.zone) .. ":")
  for i, step in ipairs(steps) do
    api.print("  " .. i .. ". " .. LP.StepFormat.Text(step, rt.ctx, rt.world))
  end
end

local function handleSlash(api, input)
  local cmd, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = (cmd or ""):lower()
  local rt = LP.runtime

  if cmd == "" or cmd == "status" then
    local ctx = rt.ctx or LP.Refresh("slash")
    if ctx then
      out(api, LP.Context.Summary(ctx))
    end
  elseif cmd == "zones" then
    printZones(api)
  elseif cmd == "route" then
    printRoute(api)
  elseif cmd == "skip" then
    local skipped = LP.Guide.Skip(rt)
    out(api, skipped and ("skipped: " .. LP.StepFormat.Text(skipped, rt.ctx, rt.world)) or "nothing to skip.")
  elseif cmd == "replan" then
    out(api, "planning a new route...")
    LP.Guide.Replan(rt)
  elseif cmd == "show" or cmd == "hide" then
    LP.Store.SetSetting(api, "hidden", cmd == "hide" or nil)
    local view = LP.Guide.View(rt)
    if cmd == "show" then view:Show() else view:Hide() end
  elseif cmd == "dump" then
    local ctx = LP.Refresh("dump")
    if ctx then
      local n = LP.Store.AddDump(api, ctx, rest ~= "" and rest or nil)
      out(api, "saved this character's context (" .. n .. " stored). It is written to SavedVariables "
        .. "when you log out or /reload.")
    end
  elseif cmd == "spec" then
    local wanted = rest:lower()
    if wanted == "auto" or wanted == "" then
      LP.Store.SetSetting(api, "specOverride", nil)
      out(api, "spec: detected from talents")
    elseif SPEC_ALIASES[wanted] then
      LP.Store.SetSetting(api, "specOverride", SPEC_ALIASES[wanted])
      out(api, "spec set to " .. SPEC_ALIASES[wanted])
    else
      out(api, "unknown spec '" .. rest .. "'. Use arms, fury, prot or auto.")
      return
    end
    LP.Refresh("spec")
  else
    out(api, "commands: /lp (status), /lp route, /lp skip, /lp replan, /lp show, /lp hide, /lp zones, "
      .. "/lp dump [label], /lp spec arms|fury|prot|auto")
  end
end

---Start the addon. In game this runs once at load with api = _G.
function LP.Boot(api)
  local function report(where, err)
    out(api, "error in " .. tostring(where) .. ": " .. tostring(err))
  end
  local bus = LP.Events.New(report)
  local scheduler = LP.Scheduler.New({ clock = api.debugprofilestop, budgetMs = 4, onError = report })
  LP.runtime = { api = api, bus = bus, scheduler = scheduler, sessionTurnedIn = {} }
  LP.Guide.Init(LP.runtime)

  bus:On("PLAYER_LOGIN", function()
    LP.Store.Init(api)
    LP.Guide.Restore(LP.runtime)
    LP.Refresh("login")
  end)
  bus:On("QUEST_TURNED_IN", function(questId)
    if type(questId) == "number" then
      LP.runtime.sessionTurnedIn[questId] = true
    end
  end)
  local function refreshSoon(event)
    return function()
      scheduler:Debounce("refresh", LP.REFRESH_DEBOUNCE_MS, function()
        LP.Refresh(event)
      end)
    end
  end
  for _, event in ipairs({ "PLAYER_LEVEL_UP", "QUEST_TURNED_IN", "QUEST_ACCEPTED", "QUEST_REMOVED",
    "ZONE_CHANGED_NEW_AREA" }) do
    bus:On(event, refreshSoon(event))
  end
  bus:On("LP_CONTEXT_UPDATED", function(ctx)
    LP.EnsureWorld(ctx) -- load the data pack first, so the frame never flashes "no quest data"
    LP.Guide.Render(LP.runtime, ctx) -- progress updates right away; planning follows in the background
    LP.PlanZones(ctx)
  end)

  LP.WowEvents.Bind(api, bus, GAME_EVENTS, function()
    scheduler:Tick()
    LP.Guide.Tick(LP.runtime)
  end)

  api.SLASH_LEVELPATH1 = "/lp"
  api.SlashCmdList = api.SlashCmdList or {}
  api.SlashCmdList.LEVELPATH = function(input)
    handleSlash(api, input)
  end
  return LP.runtime
end

-- In game CreateFrame exists, so boot with the real API. The test loader leaves it undefined.
if CreateFrame then
  LP.Boot(_G)
end
