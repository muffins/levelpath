-- Place names from the game client, for step text (Format/Place.lua words them):
--   * towns: the flight points on each zone's map (C_TaxiMap), read once with the zone geometry;
--   * areas: the name of the explored area at a spot (C_MapExplorationInfo + C_Map.GetAreaInfo), the
--     same source the world map uses for its area labels. Unexplored spots have no name.
-- UNVERIFIED on WoW Forever: both APIs exist on the Classic clients; when either is missing or fails,
-- the text falls back to the part of the zone ("in the northern Barrens").
local _, LP = ...

local Places = {}
LP.Places = Places

local function xy(position)
  if type(position) ~= "table" then
    return nil, nil
  end
  if position.GetXY then
    return position:GetXY()
  end
  return position.x, position.y
end

---@param zones table [areaId] = {uiMapId, instance}
---@return table [areaId] = {{name, x, y}, ...} (map percent), only zones with towns
function Places.Towns(api, zones)
  local taxi = api.C_TaxiMap
  local towns = {}
  if not (taxi and taxi.GetTaxiNodesForMap) then
    return towns
  end
  for areaId, zone in pairs(zones) do
    if (zone.uiMapId or 0) > 0 and not zone.instance then
      local ok, nodes = pcall(taxi.GetTaxiNodesForMap, zone.uiMapId)
      local list, seen = {}, {}
      for _, node in ipairs(ok and type(nodes) == "table" and nodes or {}) do
        local name = type(node.name) == "string" and node.name:match("^%s*([^,]-)%s*,") or node.name
        local x, y = xy(node.position)
        if type(name) == "string" and name ~= "" and not seen[name] and x and y and x >= 0 and x <= 1
          and y >= 0 and y <= 1 then
          seen[name] = true
          list[#list + 1] = { name = name, x = x * 100, y = y * 100 }
        end
      end
      if #list > 0 then
        table.sort(list, function(a, b) return a.name < b.name end)
        towns[areaId] = list
      end
    end
  end
  return towns
end

---The game's name for the explored area at a point, or nil.
function Places.AreaAt(api, world, point)
  local explore, map = api.C_MapExplorationInfo, api.C_Map
  if not (point and explore and explore.GetExploredAreaIDsAtPosition and map and map.GetAreaInfo
          and api.CreateVector2D) then
    return nil
  end
  local zone = world.zones[point.zone]
  if not (zone and (zone.uiMapId or 0) > 0) then
    return nil
  end
  local ok, ids = pcall(explore.GetExploredAreaIDsAtPosition, zone.uiMapId,
    api.CreateVector2D(point.x / 100, point.y / 100))
  if not ok or type(ids) ~= "table" then
    return nil
  end
  for _, id in ipairs(ids) do
    local nameOk, name = pcall(map.GetAreaInfo, id)
    if nameOk and type(name) == "string" and name ~= "" then
      return name
    end
  end
  return nil
end
