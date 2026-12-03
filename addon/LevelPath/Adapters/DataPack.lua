-- Loads the generated data pack (a load-on-demand addon) for the player's faction.
--
-- A load-on-demand addon cannot share this addon's private namespace, so the pack publishes itself
-- in the global LevelPathData[faction], where any addon could read or change it. To keep that window
-- short, the pack is checked (schema, faction, tables) the moment it loads, kept privately, and its
-- global entry is removed.
local _, LP = ...

local DataPack = {}
LP.DataPack = DataPack

-- Must match PACK_SCHEMA in pipeline/levelpath_pipeline/emit_lua.py.
DataPack.SCHEMA = 1

local TABLES = { "quests", "npcs", "objects", "zones", "items" }

function DataPack.Name(faction)
  return "LevelPath_Data_" .. tostring(faction)
end

---Check that a published pack has the shape this version of the addon reads.
---@return boolean ok, string|nil reason
function DataPack.Validate(pack, faction)
  if type(pack) ~= "table" then
    return false, "the data pack is not a table"
  end
  local meta = pack.meta
  if type(meta) ~= "table" then
    return false, "the data pack has no metadata"
  end
  if meta.schema ~= DataPack.SCHEMA then
    return false, string.format("the data pack has schema %s, this LevelPath needs %d; rebuild or update it",
      tostring(meta.schema), DataPack.SCHEMA)
  end
  if meta.faction ~= faction then
    return false, "the data pack is for " .. tostring(meta.faction) .. ", not " .. tostring(faction)
  end
  for _, name in ipairs(TABLES) do
    if type(pack[name]) ~= "table" then
      return false, "the data pack has no " .. name .. " table"
    end
  end
  return true, nil
end

local captured = {}

---@return table|nil pack
---@return string|nil reason why it could not be loaded
function DataPack.Load(api, faction)
  if captured[faction] then
    return captured[faction], nil
  end
  local function published()
    return type(api.LevelPathData) == "table" and api.LevelPathData[faction] or nil
  end
  if not published() then
    local load = (api.C_AddOns and api.C_AddOns.LoadAddOn) or api.LoadAddOn
    if not load then
      return nil, "this client has no LoadAddOn API"
    end
    local loaded, reason = load(DataPack.Name(faction))
    if not loaded then
      return nil, tostring(reason or "not installed")
    end
  end
  local pack = published()
  if not pack then
    return nil, "the data pack loaded but published no data"
  end
  local ok, reason = DataPack.Validate(pack, faction)
  if not ok then
    return nil, reason
  end
  captured[faction] = pack
  api.LevelPathData[faction] = nil
  if next(api.LevelPathData) == nil then
    api.LevelPathData = nil
  end
  return pack, nil
end
