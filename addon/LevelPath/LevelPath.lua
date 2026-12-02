-- Bootstrap: wires the pure modules to the game. Kept thin; LP.Boot(api) is what tests drive.
local _, LP = ...

local GAME_EVENTS = {
  "PLAYER_LOGIN",
  "PLAYER_LEVEL_UP",
  "QUEST_TURNED_IN",
  "QUEST_ACCEPTED",
  "QUEST_REMOVED",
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
  rt.ctx = result
  rt.bus:Emit("LP_CONTEXT_UPDATED", result, reason)
  return result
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
    out(api, "commands: /lp (status), /lp dump [label], /lp spec arms|fury|prot|auto")
  end
end

---Start the addon. In game this runs once at load with api = _G.
function LP.Boot(api)
  local function report(where, err)
    out(api, "error in " .. tostring(where) .. ": " .. tostring(err))
  end
  local bus = LP.Events.New(report)
  local scheduler = LP.Scheduler.New({ clock = api.debugprofilestop, budgetMs = 4, onError = report })
  LP.runtime = { api = api, bus = bus, scheduler = scheduler }

  bus:On("PLAYER_LOGIN", function()
    LP.Store.Init(api)
    LP.Refresh("login")
  end)
  local function refreshSoon(event)
    return function()
      scheduler:Debounce("refresh", LP.REFRESH_DEBOUNCE_MS, function()
        LP.Refresh(event)
      end)
    end
  end
  for _, event in ipairs({ "PLAYER_LEVEL_UP", "QUEST_TURNED_IN", "QUEST_ACCEPTED", "QUEST_REMOVED" }) do
    bus:On(event, refreshSoon(event))
  end

  LP.WowEvents.Bind(api, bus, GAME_EVENTS, function()
    scheduler:Tick()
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
