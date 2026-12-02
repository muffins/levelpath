-- Horde faction profile. Most faction behavior comes from data (quest race masks, NPC
-- friendliness), so this stays small. Alliance.lua will mirror it.
local _, LP = ...

LP.Profiles.Register("faction", {
  id = "Horde",
  raceIds = LP.Races.IdsForFaction("Horde"),
  friendlyToken = "H",
})
