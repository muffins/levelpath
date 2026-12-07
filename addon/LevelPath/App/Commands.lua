-- Slash commands (/lp ...).
local _, LP = ...

local Commands = {}
LP.Commands = Commands

local SPEC_ALIASES = {
  arms = "ARMS", fury = "FURY", prot = "PROTECTION", protection = "PROTECTION",
}

Commands.HELP = "commands: /lp (status), /lp route, /lp skip, /lp replan, /lp show, /lp hide, /lp min, "
  .. "/lp zones, /lp dump [label], /lp dump clear, /lp spec arms|fury|prot|auto"

local function printZones(rt)
  local api = rt.api
  if rt.worldError then
    LP.App.Print(rt, "no quest data: " .. LP.DataPack.Name(rt.ctx and rt.ctx.faction or "?")
      .. " could not be loaded (" .. rt.worldError .. "). Build it with the pipeline and deploy it.")
    return
  end
  if not rt.zones then
    LP.App.Print(rt, "still planning; try again in a moment.")
    return
  end
  LP.App.Print(rt, "best zones for you right now:")
  for _, line in ipairs(LP.ZoneReport.Lines(rt.zones.ranking, rt.world, rt.zones.currentZone, 5)) do
    api.print("  " .. line)
  end
  local advice = LP.ZoneReport.AdviceLine(rt.zones.advice, rt.world)
  if advice then
    api.print("  " .. advice)
  end
end

local function printRoute(rt)
  if not (rt.route and rt.world and rt.ctx) then
    LP.App.Print(rt, "no route yet.")
    return
  end
  local steps = LP.Progress.Upcoming(rt.route.steps, rt.ctx, rt.world, rt.route.skipped, 6)
  if #steps == 0 then
    LP.App.Print(rt, "route finished; a new one is being planned.")
    return
  end
  LP.App.Print(rt, "next steps in " .. LP.World.ZoneName(rt.world, rt.route.zone) .. ":")
  for i, step in ipairs(steps) do
    rt.api.print("  " .. i .. ". " .. LP.StepFormat.Text(step, rt.ctx, rt.world, LP.Guide.Places(rt)))
  end
end

local function setSpec(rt, rest)
  local wanted = rest:lower()
  if wanted == "auto" or wanted == "" then
    LP.Store.SetSetting(rt.api, "specOverride", nil)
    LP.App.Print(rt, "spec: detected from talents")
  elseif SPEC_ALIASES[wanted] then
    LP.Store.SetSetting(rt.api, "specOverride", SPEC_ALIASES[wanted])
    LP.App.Print(rt, "spec set to " .. SPEC_ALIASES[wanted])
  else
    LP.App.Print(rt, "unknown spec '" .. rest .. "'. Use arms, fury, prot or auto.")
    return
  end
  LP.App.Refresh(rt, "spec")
end

---Run one /lp command.
function Commands.Handle(rt, input)
  local cmd, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = (cmd or ""):lower()
  local api = rt.api

  if cmd == "" or cmd == "status" then
    local ctx = rt.ctx or LP.App.Refresh(rt, "slash")
    if ctx then
      LP.App.Print(rt, LP.Context.Summary(ctx))
    end
  elseif cmd == "zones" then
    printZones(rt)
  elseif cmd == "route" then
    printRoute(rt)
  elseif cmd == "skip" then
    local skipped = LP.Guide.Skip(rt)
    LP.App.Print(rt, skipped and ("skipped: " .. LP.StepFormat.Text(skipped, rt.ctx, rt.world, LP.Guide.Places(rt)))
      or "nothing to skip.")
  elseif cmd == "replan" then
    LP.App.Print(rt, "planning a new route...")
    LP.Guide.Replan(rt)
  elseif cmd == "show" or cmd == "hide" then
    LP.Store.SetSetting(api, "hidden", cmd == "hide" or nil)
    local view = LP.Guide.View(rt)
    if cmd == "show" then view:Show() else view:Hide() end
  elseif cmd == "min" or cmd == "minimize" then
    local view = LP.Guide.View(rt)
    view:SetMinimized(not view.minimized)
    LP.Store.SetSetting(api, "minimized", view.minimized or nil)
  elseif cmd == "dump" and rest:lower() == "clear" then
    LP.App.Print(rt, "removed " .. LP.Store.ClearDumps(api) .. " saved contexts.")
  elseif cmd == "dump" then
    local ctx = LP.App.Refresh(rt, "dump")
    if ctx then
      local n = LP.Store.AddDump(api, ctx, rest ~= "" and rest or nil)
      LP.App.Print(rt, "saved this character's context (" .. n .. " stored). It is written to SavedVariables "
        .. "when you log out or /reload.")
    end
  elseif cmd == "spec" then
    setSpec(rt, rest)
  else
    LP.App.Print(rt, Commands.HELP)
  end
end
