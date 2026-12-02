-- Measures each zone's map in world yards using C_Map, so the planner can compute real distances.
-- For a map, world(u, v) = W(0,0) + u * (W(1,0) - W(0,0)) + v * (W(0,1) - W(0,0)), with u, v in 0..1.
-- Measuring three corners handles any orientation of map axes against world axes.
local _, LP = ...

local Geometry = {}
LP.Geometry = Geometry

local function worldPos(api, uiMapId, u, v)
  local continent, pos = api.C_Map.GetWorldPosFromMapPos(uiMapId, api.CreateVector2D(u, v))
  if not continent or not pos then
    return nil
  end
  local x, y = pos:GetXY()
  return continent, x, y
end

---@param zones table [areaId] = {uiMapId = ...}
---@return table geometry [areaId] = {continent, ox, oy, ux, uy, vx, vy}
function Geometry.Measure(api, zones)
  local geometry = {}
  if not (api.C_Map and api.C_Map.GetWorldPosFromMapPos and api.CreateVector2D) then
    return geometry
  end
  for areaId, zone in pairs(zones) do
    local id = zone.uiMapId
    if id and id > 0 then
      local c0, x0, y0 = worldPos(api, id, 0, 0)
      local c1, x1, y1 = worldPos(api, id, 1, 0)
      local c2, x2, y2 = worldPos(api, id, 0, 1)
      if c0 and c0 == c1 and c0 == c2 then
        geometry[areaId] = {
          continent = c0, ox = x0, oy = y0,
          ux = x1 - x0, uy = y1 - y0,
          vx = x2 - x0, vy = y2 - y0,
        }
      end
    end
  end
  return geometry
end
