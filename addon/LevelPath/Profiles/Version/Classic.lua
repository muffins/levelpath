-- XP rules for the original Classic (1.x) game. Forever.lua derives from these.
local _, LP = ...

local floor, min = math.floor, math.min

local Classic = {
  id = "classic",
  maxLevel = 60,
  -- Lowest quest-XP multiplier, in tenths. Classic bottoms out at 10% for quests far below you.
  questXPFloor = 1,
  -- Quests the log can hold at once (Classic 1.x: 20). The context reader prefers the client's own
  -- C_QuestLog.GetMaxNumQuestsCanAccept() when it exists, so a different Forever limit is picked up.
  questLogSize = 20,
}
LP.VersionClassic = Classic

---Quest XP rounding, copied from Questie's Database/QuestXP/QuestieXP.lua
---(Questie e91f9c36b25b7f9e0591a74ae41d57c7905ba3e1), which in turn follows cMaNGOS.
local function roundQuestXP(xp)
  if xp <= 100 then
    return 5 * floor((xp + 2) / 5)
  elseif xp <= 500 then
    return 10 * floor((xp + 5) / 10)
  elseif xp <= 1000 then
    return 25 * floor((xp + 12) / 25)
  end
  return 50 * floor((xp + 25) / 50)
end
Classic.roundQuestXP = roundQuestXP

---XP for turning in a quest, after the level penalty.
---Multiplier (in tenths) = 2 * (questLevel - playerLevel) + 20, clamped to [questXPFloor, 10]:
---full XP up to 5 levels above the quest, then 80%, 60%, ... down to the floor.
---@param baseXp number full-rate XP from QuestieDB's QuestXP data
---@param questLevel number
---@param playerLevel number
---@param opts {maxLevel: number|nil, bonus: number|nil}|nil bonus = extra multiplier, e.g. 0.1
function Classic.questXP(baseXp, questLevel, playerLevel, opts)
  local self = opts and opts.profile or Classic
  local maxLevel = opts and opts.maxLevel or self.maxLevel
  if not baseXp or baseXp <= 0 or not questLevel or questLevel <= 0 then
    return 0
  end
  if playerLevel >= maxLevel then
    return 0
  end
  local multiplier = LP.Util.Clamp(2 * (questLevel - playerLevel) + 20, self.questXPFloor, 10)
  local xp = roundQuestXP(baseXp * multiplier / 10)
  return floor(xp * (1 + (opts and opts.bonus or 0)))
end

---Highest mob level that gives no XP ("gray") for a player level.
---UNVERIFIED: from community documentation of Classic, not checked in game yet.
function Classic.grayLevel(playerLevel)
  if playerLevel <= 5 then
    return 0
  elseif playerLevel <= 39 then
    return playerLevel - floor(playerLevel / 10) - 5
  elseif playerLevel <= 59 then
    return playerLevel - floor(playerLevel / 5) - 1
  end
  return playerLevel - 9
end

---"Zero difference" used to scale XP for mobs below your level.
---UNVERIFIED: from community documentation of Classic, not checked in game yet.
local function zeroDifference(playerLevel)
  if playerLevel <= 7 then return 5 end
  if playerLevel <= 9 then return 6 end
  if playerLevel <= 11 then return 7 end
  if playerLevel <= 15 then return 8 end
  if playerLevel <= 19 then return 9 end
  if playerLevel <= 29 then return 11 end
  if playerLevel <= 39 then return 12 end
  if playerLevel <= 44 then return 13 end
  if playerLevel <= 49 then return 14 end
  if playerLevel <= 54 then return 15 end
  if playerLevel <= 59 then return 16 end
  return 17
end

---XP for one kill. UNVERIFIED formula (community documentation); tests pin only its shape until
---it is checked against real kills via the session report.
---@param opts {elite: boolean|nil, rested: boolean|nil, maxLevel: number|nil}|nil
function Classic.mobXP(playerLevel, mobLevel, opts)
  local self = opts and opts.profile or Classic
  local maxLevel = opts and opts.maxLevel or self.maxLevel
  if playerLevel >= maxLevel or mobLevel <= self.grayLevel(playerLevel) then
    return 0
  end
  local base = playerLevel * 5 + 45
  local xp
  if mobLevel >= playerLevel then
    xp = base * (1 + 0.05 * min(mobLevel - playerLevel, 4))
  else
    xp = base * (1 - (playerLevel - mobLevel) / zeroDifference(playerLevel))
  end
  if opts and opts.elite then
    xp = xp * 2
  end
  if opts and opts.rested then
    xp = xp * 2
  end
  return floor(xp)
end

LP.Profiles.Register("version", Classic)
