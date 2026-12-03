-- Bootstrap: wires the game's events to the app. Kept thin; LP.Boot(api) is what tests drive.
local _, LP = ...

-- Events that can change what is worth doing: refresh after a short quiet period.
local REFRESH_EVENTS = {
  "PLAYER_LEVEL_UP", "QUEST_TURNED_IN", "QUEST_ACCEPTED", "QUEST_REMOVED", "ZONE_CHANGED_NEW_AREA",
}
-- Events that usually only move progress along (objective counters, kill XP): refresh quickly.
-- The context diff decides whether they also need a re-plan.
local PROGRESS_EVENTS = { "QUEST_LOG_UPDATE", "PLAYER_XP_UPDATE" }

local GAME_EVENTS = { "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD" }
for _, list in ipairs({ REFRESH_EVENTS, PROGRESS_EVENTS }) do
  for _, event in ipairs(list) do
    GAME_EVENTS[#GAME_EVENTS + 1] = event
  end
end
LP.GAME_EVENTS = GAME_EVENTS

---Start the addon. In game this runs once at load with api = _G.
function LP.Boot(api)
  local App = LP.App
  local rt
  local function report(where, err)
    App.Print(rt, "error in " .. tostring(where) .. ": " .. tostring(err))
  end
  local bus = LP.Events.New(report)
  local scheduler = LP.Scheduler.New({ clock = api.debugprofilestop, budgetMs = 4, onError = report })
  rt = App.New(api, bus, scheduler)
  LP.runtime = rt
  LP.Guide.Init(rt)

  bus:On("PLAYER_LOGIN", function()
    LP.Store.Init(api)
    LP.Guide.Restore(rt)
    App.Refresh(rt, "login")
  end)
  -- Login is handled above; this catches loading screens after it (entering or leaving an instance).
  bus:On("PLAYER_ENTERING_WORLD", function(isLogin, isReload)
    if rt.ctx and not isLogin and not isReload then
      App.RefreshSoon(rt, "PLAYER_ENTERING_WORLD")
    end
  end)
  bus:On("QUEST_TURNED_IN", function(questId)
    if type(questId) == "number" then
      rt.sessionTurnedIn[questId] = true
    end
  end)
  for _, event in ipairs(REFRESH_EVENTS) do
    bus:On(event, function()
      App.RefreshSoon(rt, event)
    end)
  end
  for _, event in ipairs(PROGRESS_EVENTS) do
    bus:On(event, function()
      if rt.ctx then -- the client fires these during loading, before PLAYER_LOGIN
        App.RefreshSoon(rt, event, App.PROGRESS_DEBOUNCE_MS)
      end
    end)
  end
  bus:On("LP_CONTEXT_UPDATED", function(ctx, reason, diff)
    App.OnContext(rt, ctx, reason, diff)
  end)
  bus:On("LP_ZONES_UPDATED", function(zones)
    LP.Guide.OnZones(rt, zones)
  end)
  bus:On("LP_REPLAN_REQUESTED", function()
    rt.rescoreRequested = true
    App.Refresh(rt, "replan")
  end)

  LP.WowEvents.Bind(api, bus, GAME_EVENTS, function()
    scheduler:Tick()
    LP.Guide.Tick(rt)
  end)

  api.SLASH_LEVELPATH1 = "/lp"
  api.SlashCmdList = api.SlashCmdList or {}
  api.SlashCmdList.LEVELPATH = function(input)
    LP.Commands.Handle(rt, input)
  end
  return rt
end

-- In game CreateFrame exists, so boot with the real API. The test loader leaves it undefined.
if CreateFrame then
  LP.Boot(_G)
end
