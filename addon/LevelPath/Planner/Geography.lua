-- Distances and travel time. Points are {zone = areaId, x = 0..100, y = 0..100} (map percent).
-- With measured geometry, a point maps to world yards as origin + u*(x/100) + v*(y/100); without it,
-- distances inside one zone fall back to an assumed zone size. Pure Lua: no WoW API.
local _, LP = ...

local Geo = {}
LP.Geography = Geo

local sqrt = math.sqrt

Geo.DEFAULTS = {
  runYardsPerSecond = 7, -- normal run speed (UNVERIFIED for Forever; tune with session data)
  assumedZoneYards = 1500, -- zone width/height when geometry is unknown
  crossContinentSeconds = 420, -- boat or zeppelin, including the wait
  unknownSeconds = 180, -- when we cannot tell at all
}

---@return number|nil continent, number|nil wx, number|nil wy
function Geo.ToWorld(world, point)
  local g = point and world.geometry and world.geometry[point.zone]
  if not g then
    return nil
  end
  local u, v = point.x / 100, point.y / 100
  return g.continent, g.ox + u * g.ux + v * g.vx, g.oy + u * g.uy + v * g.vy
end

---Straight-line distance in yards, or nil when unknown (no geometry, or different continents).
function Geo.Distance(world, a, b, opts)
  if not a or not b then
    return nil
  end
  local ca, ax, ay = Geo.ToWorld(world, a)
  local cb, bx, by = Geo.ToWorld(world, b)
  if ca and cb then
    if ca ~= cb then
      return nil
    end
    return sqrt((ax - bx) ^ 2 + (ay - by) ^ 2)
  end
  if a.zone == b.zone then
    local size = (opts and opts.assumedZoneYards) or Geo.DEFAULTS.assumedZoneYards
    return sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) / 100 * size
  end
  return nil
end

---Full option table from partial overrides. Merge once and reuse: TravelSeconds runs thousands of
---times per plan, so it takes complete options rather than merging on every call.
function Geo.Options(overrides)
  return LP.Util.Merge(Geo.DEFAULTS, overrides)
end

---Seconds to get from a to b on foot (or by boat between continents).
---@param opts table|nil a complete option table from Geo.Options(), or nil for the defaults
function Geo.TravelSeconds(world, a, b, opts)
  local o = opts or Geo.DEFAULTS
  if not a or not b then
    return o.unknownSeconds
  end
  local d = Geo.Distance(world, a, b, o)
  if d then
    return d / o.runYardsPerSecond
  end
  local ca = Geo.ToWorld(world, a)
  local cb = Geo.ToWorld(world, b)
  if ca and cb and ca ~= cb then
    return o.crossContinentSeconds
  end
  return o.unknownSeconds
end

---Seconds along a path of points (nil points are skipped).
function Geo.PathSeconds(world, points, opts)
  local total, last = 0, nil
  for i = 1, #points do
    local p = points[i]
    if p then
      if last then
        total = total + Geo.TravelSeconds(world, last, p, opts)
      end
      last = p
    end
  end
  return total
end

---Where an NPC or object usually stands: its precomputed spawn center {zone, x, y}, or nil.
function Geo.EntityPoint(world, kind, id)
  local entity = (kind == "npc" and world.npcs or world.objects)[id]
  return entity and entity.center or nil
end

---Average of points that share the first point's zone (map percent is only comparable within a zone).
function Geo.Centroid(points)
  local first = points[1]
  if not first then
    return nil
  end
  local sx, sy, n = 0, 0, 0
  for _, p in ipairs(points) do
    if p.zone == first.zone then
      sx, sy, n = sx + p.x, sy + p.y, n + 1
    end
  end
  return { zone = first.zone, x = sx / n, y = sy / n }
end
