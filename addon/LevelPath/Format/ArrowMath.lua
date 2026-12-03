-- Direction and distance for the built-in waypoint arrow. Pure math: no WoW API, unit-tested.
--
-- Convention (to verify in game; TomTom is preferred when installed): world positions from
-- C_Map.GetWorldPosFromMapPos have x pointing north and y pointing west, and GetPlayerFacing()
-- returns radians counter-clockwise from north. The bearing below uses the same convention, so
-- (bearing - facing) is how far to turn left. A texture rotated by that angle points at the target.
local _, LP = ...

local ArrowMath = {}
LP.ArrowMath = ArrowMath

local atan2, pi, sqrt = math.atan2, math.pi, math.sqrt

---Normalize an angle to (-pi, pi].
function ArrowMath.Normalize(angle)
  while angle > pi do
    angle = angle - 2 * pi
  end
  while angle <= -pi do
    angle = angle + 2 * pi
  end
  return angle
end

---@return number|nil angle to turn (radians, counter-clockwise positive), number|nil distance in yards
function ArrowMath.Relative(world, from, to, facing)
  local ca, ax, ay = LP.Geography.ToWorld(world, from)
  local cb, bx, by = LP.Geography.ToWorld(world, to)
  if not ca or not cb or ca ~= cb or not facing then
    return nil, nil
  end
  local north, west = bx - ax, by - ay
  local distance = sqrt(north * north + west * west)
  if distance < 1e-6 then
    return 0, 0
  end
  local bearing = atan2(west, north)
  return ArrowMath.Normalize(bearing - facing), distance
end
