-- Loads the generated data pack (a load-on-demand addon) for the player's faction.
local _, LP = ...

local DataPack = {}
LP.DataPack = DataPack

function DataPack.Name(faction)
  return "LevelPath_Data_" .. tostring(faction)
end

---@return table|nil pack LevelPathData[faction]
---@return string|nil reason why it could not be loaded
function DataPack.Load(api, faction)
  local function current()
    return api.LevelPathData and api.LevelPathData[faction] or nil
  end
  if current() then
    return current(), nil
  end
  local load = (api.C_AddOns and api.C_AddOns.LoadAddOn) or api.LoadAddOn
  if not load then
    return nil, "this client has no LoadAddOn API"
  end
  local loaded, reason = load(DataPack.Name(faction))
  if not loaded then
    return nil, tostring(reason or "not installed")
  end
  local pack = current()
  if not pack then
    return nil, "the data pack loaded but published no data"
  end
  return pack, nil
end
