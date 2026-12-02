-- Forwards game events and per-frame updates into the pure event bus and scheduler.
local _, LP = ...

local WowEvents = {}
LP.WowEvents = WowEvents

---@param api table _G in game
---@param bus table from LP.Events.New()
---@param events string[] game events to forward
---@param onUpdate fun()|nil called every frame
---@return table frame
function WowEvents.Bind(api, bus, events, onUpdate)
  local frame = api.CreateFrame("Frame", "LevelPathEventFrame")
  for _, event in ipairs(events) do
    frame:RegisterEvent(event)
  end
  frame:SetScript("OnEvent", function(_, event, ...)
    bus:Emit(event, ...)
  end)
  if onUpdate then
    frame:SetScript("OnUpdate", function()
      onUpdate()
    end)
  end
  return frame
end
