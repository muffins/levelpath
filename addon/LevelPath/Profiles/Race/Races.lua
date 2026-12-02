-- Race facts: game race ID -> faction and the bit that race occupies in quest race masks.
-- Source: QuestieDB src/corrections/enum/expansions.lua `raceMaskById` (Forever flavor),
-- checked at QuestieDB 8c4574e62938486bafb57357125b48efe81fb25d. Note that race IDs are not bit
-- positions: Skyborne IDs 95/96 occupy bits 32/33.
local _, LP = ...

local Races = {}
LP.Races = Races

local BY_ID = {
  [1] = { id = 1, token = "Human", faction = "Alliance", bit = 0 },
  [2] = { id = 2, token = "Orc", faction = "Horde", bit = 1 },
  [3] = { id = 3, token = "Dwarf", faction = "Alliance", bit = 2 },
  [4] = { id = 4, token = "NightElf", faction = "Alliance", bit = 3 },
  [5] = { id = 5, token = "Scourge", faction = "Horde", bit = 4 },
  [6] = { id = 6, token = "Tauren", faction = "Horde", bit = 5 },
  [7] = { id = 7, token = "Gnome", faction = "Alliance", bit = 6 },
  [8] = { id = 8, token = "Troll", faction = "Horde", bit = 7 },
  [95] = { id = 95, token = "Skyborne", faction = "Alliance", bit = 32 },
  [96] = { id = 96, token = "Skyborne", faction = "Horde", bit = 33 },
}

---@param raceId integer
---@return table|nil {id, token, faction, bit}
function Races.Get(raceId)
  return BY_ID[raceId]
end

---@return integer[] race IDs of a faction, ascending
function Races.IdsForFaction(faction)
  local ids = {}
  for id, race in pairs(BY_ID) do
    if race.faction == faction then
      ids[#ids + 1] = id
    end
  end
  table.sort(ids)
  return ids
end

---Mask with every race of a faction set (exact even above 32 bits).
function Races.FactionMask(faction)
  local mask = 0
  for _, id in ipairs(Races.IdsForFaction(faction)) do
    mask = mask + 2 ^ BY_ID[id].bit
  end
  return mask
end
