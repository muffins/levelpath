-- A few words about where a point is, for step text: "at Crossroads", "near Crossroads",
-- "west of Crossroads", "in the Forgotten Pools", or the part of the zone ("in the northern Barrens").
--
-- Sources, best first: the area name the game gives for that spot (explored areas only; passed in by
-- the caller), the nearest town (world.towns, read from flight points in game), the part of the zone.
-- Pure: no WoW API.
local _, LP = ...

local Place = {}
LP.Place = Place

-- How far from a town (yards) a point is "at" it, "near" it, or described by its direction from it.
Place.TOWN_YARDS = 150
Place.NEAR_YARDS = 450
Place.DIRECTION_YARDS = 1000

-- A zone is split into thirds each way for "northern", "central" and so on.
local LOW, HIGH = 35, 65

local DIRECTIONS = { "east", "northeast", "north", "northwest", "west", "southwest", "south", "southeast" }

---"The Crossroads" -> "the Crossroads" (for use inside a sentence); other names are unchanged.
function Place.InSentence(name)
  return (name:gsub("^The ", "the "))
end

-- Yards per map percent across and down a zone (measured geometry, else the assumed zone size).
local function scale(world, zone)
  local g = world.geometry and world.geometry[zone]
  if g then
    return math.sqrt(g.ux * g.ux + g.uy * g.uy) / 100, math.sqrt(g.vx * g.vx + g.vy * g.vy) / 100
  end
  local size = LP.Geography.DEFAULTS.assumedZoneYards / 100
  return size, size
end

---Compass direction from `from` to `to` (same zone), e.g. "northwest".
function Place.Direction(world, from, to)
  local sx, sy = scale(world, to.zone)
  local east, north = (to.x - from.x) * sx, (from.y - to.y) * sy
  local angle = math.atan2(north, east)
  local sector = math.floor((angle + math.pi / 8) / (math.pi / 4)) % 8
  return DIRECTIONS[sector + 1]
end

---The nearest town in the point's zone and its distance in yards, or nil.
function Place.NearestTown(world, point)
  local best, bestYards
  for _, town in ipairs(world.towns and world.towns[point.zone] or {}) do
    local yards = LP.Geography.Distance(world, point, { zone = point.zone, x = town.x, y = town.y })
    if yards and (not bestYards or yards < bestYards) then
      best, bestYards = town, yards
    end
  end
  return best, bestYards
end

---"northern", "southwestern", "central", ...
function Place.Region(point)
  local ns = point.y < LOW and "north" or (point.y > HIGH and "south" or "")
  local ew = point.x < LOW and "west" or (point.x > HIGH and "east" or "")
  if ns == "" and ew == "" then
    return "central"
  end
  return ns .. ew .. "ern"
end

---Describe a point.
---@param areaName string|nil the game's name for the area at that spot, if known
---@return table {phrase = "at Crossroads", name = "Crossroads", namesZone = boolean}
function Place.Describe(world, point, areaName)
  local zoneName = LP.World.ZoneName(world, point.zone)
  if areaName and areaName ~= "" and areaName ~= zoneName then
    local name = Place.InSentence(areaName)
    return { phrase = "in " .. name, name = name, namesZone = false }
  end
  local town, yards = Place.NearestTown(world, point)
  if town and yards <= Place.TOWN_YARDS then
    return { phrase = "at " .. town.name, name = town.name, namesZone = false }
  elseif town and yards <= Place.NEAR_YARDS then
    return { phrase = "near " .. town.name, name = "near " .. town.name, namesZone = false }
  elseif town and yards <= Place.DIRECTION_YARDS then
    local where = Place.Direction(world, { x = town.x, y = town.y, zone = point.zone }, point) .. " of " .. town.name
    return { phrase = where, name = where, namesZone = false }
  end
  local region = Place.Region(point)
  local name
  if zoneName:sub(1, 4) == "The " then
    name = "the " .. region .. " " .. zoneName:sub(5)
  else
    name = region .. " " .. zoneName
  end
  return { phrase = "in " .. name, name = name, namesZone = true }
end
