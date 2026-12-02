-- XP rules for WoW Forever: Classic rules with Forever's changes.
local _, LP = ...

local Classic = LP.VersionClassic

local Forever = setmetatable({
  id = "forever",
  -- Quest XP on Forever bottoms out at 50% instead of 10% (Questie's QuestieXP.lua: "On Forever the
  -- fractions are 100% 80% 60% 50%"). Gray quests stay worth doing, so the planner must not drop them.
  questXPFloor = 5,
}, { __index = Classic })

function Forever.questXP(baseXp, questLevel, playerLevel, opts)
  opts = opts and LP.Util.ShallowCopy(opts) or {}
  opts.profile = Forever
  return Classic.questXP(baseXp, questLevel, playerLevel, opts)
end

function Forever.mobXP(playerLevel, mobLevel, opts)
  opts = opts and LP.Util.ShallowCopy(opts) or {}
  opts.profile = Forever
  return Classic.mobXP(playerLevel, mobLevel, opts)
end

LP.Profiles.Register("version", Forever)
