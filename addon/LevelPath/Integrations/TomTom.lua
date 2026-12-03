-- Sends the current step's location to TomTom when it is installed (its arrow is well tested).
-- Without TomTom, LevelPath's own arrow in the step frame is used instead.
local _, LP = ...

local Waypoint = {}
LP.Waypoint = Waypoint

function Waypoint.HasTomTom(api)
  return type(api.TomTom) == "table" and type(api.TomTom.AddWaypoint) == "function"
end

---@return table waypoint object with :Set(world, point, title) and :Clear()
function Waypoint.New(api)
  local wp = { api = api, uid = nil, key = nil }

  function wp:Clear()
    if self.uid and Waypoint.HasTomTom(api) and api.TomTom.RemoveWaypoint then
      api.TomTom:RemoveWaypoint(self.uid)
    end
    self.uid, self.key = nil, nil
  end

  ---@return boolean true when TomTom now shows this point
  function wp:Set(world, point, title)
    if not Waypoint.HasTomTom(api) or not point then
      self:Clear()
      return false
    end
    local zone = world.zones[point.zone]
    local uiMapId = zone and zone.uiMapId
    if not uiMapId or uiMapId == 0 then
      self:Clear()
      return false
    end
    local key = uiMapId .. ":" .. point.x .. ":" .. point.y .. ":" .. tostring(title)
    if key == self.key then
      return true
    end
    self:Clear()
    self.uid = api.TomTom:AddWaypoint(uiMapId, point.x / 100, point.y / 100, {
      title = title, persistent = false, minimap = true, world = true, from = "LevelPath",
    })
    self.key = key
    return true
  end

  return wp
end
