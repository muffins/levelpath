-- A tiny hand-made world: the Barrens (where the player is), Stonetalon Mountains (better XP for a
-- level 26), Thousand Needles (good, but far), Orgrimmar (no quests) and Wailing Caverns (instance).
-- Numbers are chosen so the expected answers can be checked by hand; they are not real game data.
local F = {}

function F.pack()
  return {
    meta = { faction = "Horde", schema = 1 },
    zones = {
      [17] = { id = 17, uiMapId = 1413, name = "The Barrens" },
      [406] = { id = 406, uiMapId = 1442, name = "Stonetalon Mountains" },
      [400] = { id = 400, uiMapId = 1441, name = "Thousand Needles" },
      [1637] = { id = 1637, uiMapId = 1454, name = "Orgrimmar" },
      [718] = { id = 718, uiMapId = 279, name = "Wailing Caverns", instance = true },
    },
    npcs = {
      [1001] = { id = 1001, name = "Barrens Giver", minLevel = 30, maxLevel = 30, friendlyTo = "H",
                 center = { zone = 17, x = 52, y = 31 } },
      [1002] = { id = 1002, name = "Barrens Camp", minLevel = 30, maxLevel = 30, friendlyTo = "H",
                 center = { zone = 17, x = 45, y = 40 } },
      [1101] = { id = 1101, name = "Stonetalon Giver", minLevel = 30, maxLevel = 30, friendlyTo = "H",
                 center = { zone = 406, x = 40, y = 60 } },
      [1201] = { id = 1201, name = "Needles Giver", minLevel = 30, maxLevel = 30, friendlyTo = "H",
                 center = { zone = 400, x = 50, y = 50 } },
      [2001] = { id = 2001, name = "Gray Boar", minLevel = 17, maxLevel = 18, center = { zone = 17, x = 55, y = 35 } },
      [2002] = { id = 2002, name = "Raptor", minLevel = 19, maxLevel = 20, center = { zone = 17, x = 50, y = 45 } },
      [2101] = { id = 2101, name = "Harpy", minLevel = 24, maxLevel = 25, center = { zone = 406, x = 45, y = 55 } },
      [2102] = { id = 2102, name = "Kobold", minLevel = 25, maxLevel = 26, center = { zone = 406, x = 35, y = 65 } },
      [2103] = { id = 2103, name = "Ogre Brute", minLevel = 26, maxLevel = 26, rank = 1,
                 center = { zone = 406, x = 50, y = 50 } },
      [2201] = { id = 2201, name = "Centaur", minLevel = 27, maxLevel = 28, center = { zone = 400, x = 55, y = 45 } },
    },
    objects = {},
    items = {
      [5001] = { id = 5001, name = "Raptor Horn" },
      [5002] = { id = 5002, name = "Kobold Candle" },
    },
    quests = {
      [101] = { id = 101, name = "Boar Trouble", zoneId = 17, requiredLevel = 14, questLevel = 19, baseXp = 1100,
                startNpcs = { 1001 }, endNpcs = { 1001 }, killNpcs = { 2001 } },
      [102] = { id = 102, name = "Raptor Thieves", zoneId = 17, requiredLevel = 15, questLevel = 20, baseXp = 1200,
                startNpcs = { 1001 }, endNpcs = { 1001 }, killNpcs = { 2002 } },
      [103] = { id = 103, name = "Raptor Horns", zoneId = 17, requiredLevel = 16, questLevel = 21, baseXp = 1300,
                startNpcs = { 1002 }, endNpcs = { 1002 }, killNpcs = { 2002 }, collectItems = { 5001 },
                itemNpcs = { 2002 } },
      [104] = { id = 104, name = "Harpy Raiders Again", zoneId = 17, requiredLevel = 17, questLevel = 22,
                baseXp = 1450, startNpcs = { 1002 }, endNpcs = { 1001 }, killNpcs = { 2002 } },
      [201] = { id = 201, name = "Harpies of Stonetalon", zoneId = 406, requiredLevel = 20, questLevel = 25,
                baseXp = 2100, startNpcs = { 1101 }, endNpcs = { 1101 }, killNpcs = { 2101 } },
      [202] = { id = 202, name = "Kobold Camp", zoneId = 406, requiredLevel = 21, questLevel = 26, baseXp = 2300,
                startNpcs = { 1101 }, endNpcs = { 1101 }, killNpcs = { 2102 } },
      [203] = { id = 203, name = "Kobold Candles", zoneId = 406, requiredLevel = 22, questLevel = 27, baseXp = 2450,
                startNpcs = { 1101 }, endNpcs = { 1101 }, killNpcs = { 2102 }, collectItems = { 5002 },
                itemNpcs = { 2102 } },
      [204] = { id = 204, name = "Too Hard For Now", zoneId = 406, requiredLevel = 25, questLevel = 30,
                baseXp = 2900, startNpcs = { 1101 }, endNpcs = { 1101 }, killNpcs = { 2101 } },
      [205] = { id = 205, name = "Ogre Trouble", zoneId = 406, requiredLevel = 22, questLevel = 26, baseXp = 2300,
                startNpcs = { 1101 }, endNpcs = { 1101 }, killNpcs = { 2103 } },
      -- Follow-up: only available after 202 is turned in (tests chain expansion and ordering rules).
      [206] = { id = 206, name = "Kobold Leader", zoneId = 406, requiredLevel = 22, questLevel = 26, baseXp = 2400,
                startNpcs = { 1101 }, endNpcs = { 1101 }, killNpcs = { 2102 }, preQuestSingle = { 202 } },
      [301] = { id = 301, name = "Centaur Raids", zoneId = 400, requiredLevel = 24, questLevel = 28, baseXp = 2600,
                startNpcs = { 1201 }, endNpcs = { 1201 }, killNpcs = { 2201 } },
      [401] = { id = 401, name = "Deep in the Caverns", zoneId = 718, inInstance = true, requiredLevel = 18,
                questLevel = 22, baseXp = 2000, startNpcs = { 1002 }, endNpcs = { 1002 } },
      [501] = { id = 501, name = "Alliance Only", zoneId = 406, requiredRaces = 77, requiredLevel = 20,
                questLevel = 25, baseXp = 2100, startNpcs = { 1101 }, endNpcs = { 1101 }, killNpcs = { 2101 } },
      [601] = { id = 601, name = "Already Done", zoneId = 17, requiredLevel = 10, questLevel = 15, baseXp = 900,
                startNpcs = { 1001 }, endNpcs = { 1001 }, killNpcs = { 2001 } },
      [701] = { id = 701, name = "Nowhere", zoneId = 17, requiredLevel = 10, questLevel = 25, baseXp = 900,
                startNpcs = { 9999 }, endNpcs = { 9999 } },
    },
  }
end

-- Measured geometry in yards (continent 1). world(u, v) = o + u*U + v*V.
-- A function, not a shared table, so a test that edits geometry cannot leak into other tests.
function F.geometry()
  return {
    [17] = { continent = 1, ox = 0, oy = 0, ux = 2000, uy = 0, vx = 0, vy = 3000 },
    [406] = { continent = 1, ox = -1800, oy = 0, ux = 1600, uy = 0, vx = 0, vy = 1600 },
    [400] = { continent = 1, ox = 0, oy = 3000, ux = 2000, uy = 0, vx = 0, vy = 1500 },
    [1637] = { continent = 1, ox = 1800, oy = -600, ux = 400, uy = 0, vx = 0, vy = 400 },
  }
end

-- Towns (from flight points in game): one in the Barrens, none in the other zones.
function F.towns()
  return { [17] = { { name = "Crossroads", x = 52, y = 30 } } }
end

function F.world(LP, geometry, towns)
  local world = LP.World.New(F.pack(), geometry or F.geometry())
  world.towns = towns or F.towns()
  return world
end

---Level 26 Tauren Protection warrior in the Barrens with quest 104 complete in the log.
function F.context(LP, overrides)
  local fields = {
    version = "forever", faction = "Horde", raceId = 6, classToken = "WARRIOR", classId = 1,
    spec = "PROTECTION", level = 26, xp = 8120, xpMax = 19800, maxLevel = 60,
    mapId = 1413, x = 52, y = 31,
    questLog = { [104] = { complete = true, objectives = { { done = 8, need = 8, finished = true } } } },
    completed = { [601] = true },
  }
  for k, v in pairs(overrides or {}) do
    fields[k] = v
  end
  return LP.Context.New(fields)
end

function F.profiles(LP)
  return { class = LP.Profiles.Get("class", "WARRIOR"), version = LP.Profiles.Get("version", "forever") }
end

return F
