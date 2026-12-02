-- Warrior profile. Spec-aware: the spec comes from talent points (or a manual /lp spec setting).
-- Numbers are first guesses, to be tuned from session reports.
local _, LP = ...

LP.Profiles.Register("class", LP.ClassBase.Make("WARRIOR", {
  -- Talent tab order in the Classic talent UI.
  specs = { "ARMS", "FURY", "PROTECTION" },
  params = {
    ttkEqualLevel = 22,
    downtimePerKill = 10, -- warriors have no self-healing, so they eat a lot
    rewardMinutes = { weapon = 15, shield = 0, armor = 3 },
  },
  specParams = {
    PROTECTION = {
      ttkEqualLevel = 30, -- less damage...
      downtimePerKill = 4, -- ...but far less damage taken
      safePullAtOrBelow = 3,
      safePullAbove = 2,
      rewardMinutes = { weapon = 10, shield = 8 },
    },
  },
  -- Quest IDs for the stance quests (Defensive ~10, Berserker ~30) come from the data pack once
  -- the pipeline can look them up; they are not hard-coded from memory.
  classQuests = {},
}))
