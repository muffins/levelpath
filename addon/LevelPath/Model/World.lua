-- World: the static game data the planner reads, assembled from a data pack plus zone geometry
-- measured in game. Pure Lua: no WoW API.
--
--   world.quests[id], world.npcs[id], world.objects[id], world.zones[areaId],
--   world.items[id] = {name}                                                   (from the data pack)
--   world.geometry[areaId] = {continent, ox, oy, ux, uy, vx, vy}               (yards; Adapters/Geometry.lua)
--   world.zoneByUiMap[uiMapId] = areaId                                        (derived here)
--   world.questIds = sorted list of quest IDs                                  (derived here)
local _, LP = ...

local World = {}
LP.World = World

---@param pack table {quests, npcs, objects, zones, meta}
---@param geometry table|nil
function World.New(pack, geometry)
  assert(type(pack) == "table" and type(pack.quests) == "table", "World.New needs a data pack")
  local world = {
    quests = pack.quests,
    npcs = pack.npcs or {},
    objects = pack.objects or {},
    zones = pack.zones or {},
    items = pack.items or {},
    meta = pack.meta or {},
    geometry = geometry or {},
    zoneByUiMap = {},
    towns = {}, -- [areaId] = {{name, x, y}}: set in game from flight points (Adapters/Places.lua)
    questIds = LP.Util.SortedKeys(pack.quests),
  }
  for areaId, zone in pairs(world.zones) do
    if zone.uiMapId and zone.uiMapId > 0 then
      world.zoneByUiMap[zone.uiMapId] = areaId
    end
  end
  -- NPC IDs by the zone they mostly stand in, ascending (the grind estimate reads one zone at a time).
  world.npcsByZone = {}
  for _, id in ipairs(LP.Util.SortedKeys(world.npcs)) do
    local center = world.npcs[id].center
    if center then
      local list = world.npcsByZone[center.zone]
      if not list then
        list = {}
        world.npcsByZone[center.zone] = list
      end
      list[#list + 1] = id
    end
  end
  return world
end

---Identifies the data a world was built from (source revision plus quest count), so a route saved
---against an older data pack can be recognized and rebuilt instead of pointing at stale IDs.
function World.PackId(world)
  local meta = world.meta or {}
  local source = type(meta.source) == "table" and meta.source.questiedb or nil
  local counts = type(meta.counts) == "table" and meta.counts.quests or nil
  return tostring(source or "unknown") .. ":" .. tostring(counts or #world.questIds)
end

---Zone (area ID) for a UiMap ID such as ctx.mapId, or nil.
function World.ZoneForMap(world, uiMapId)
  return uiMapId and world.zoneByUiMap[uiMapId] or nil
end

function World.ZoneName(world, areaId)
  local zone = world.zones[areaId]
  return zone and zone.name or ("zone " .. tostring(areaId))
end
