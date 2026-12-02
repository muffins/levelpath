-- Generic class behavior, driven by a small table of numbers. Specific classes (Warrior.lua, and
-- casters later) mostly just supply different numbers per spec. Every number here is a first
-- guess meant to be tuned from real session reports (design doc, milestone 6).
local _, LP = ...

local ClassBase = {}
LP.ClassBase = ClassBase

local max = math.max

ClassBase.DEFAULTS = {
  ttkEqualLevel = 20, -- seconds to kill one normal mob of your own level
  ttkPerLevelAbove = 0.15, -- +15% kill time per level the mob is above you
  ttkPerLevelBelow = 0.07, -- -7% kill time per level the mob is below you...
  ttkMinFactor = 0.4, -- ...but never faster than 40% of the equal-level time
  eliteFactor = 3, -- elites take this many times longer
  downtimePerKill = 8, -- seconds of eating/drinking/bandaging per kill
  safePullAtOrBelow = 2, -- mobs at once when they are your level or lower
  safePullAbove = 1, -- mobs at once when they are above your level
  soloEliteLevelMargin = 5, -- solo an elite quest only when it is this many levels below you
  rewardMinutes = { weapon = 10, shield = 0, armor = 3, other = 0 }, -- value of an upgrade
}

---Build a class profile from parameters.
---@param id string class token, e.g. "WARRIOR"
---@param opts {specs: string[]|nil, params: table|nil, specParams: table|nil, classQuests: table|nil}
function ClassBase.Make(id, opts)
  opts = opts or {}
  local Util = LP.Util
  local baseParams = Util.Merge(ClassBase.DEFAULTS, opts.params)
  local specParams = opts.specParams or {}
  local cache = {}

  local function params(ctx)
    local spec = ctx and ctx.spec or false
    local merged = cache[spec]
    if not merged then
      merged = Util.Merge(baseParams, spec and specParams[spec] or nil)
      cache[spec] = merged
    end
    return merged
  end

  local profile = {
    id = id,
    specs = opts.specs or {},
    classQuests = opts.classQuests or {},
  }

  ---The merged numbers in effect for this context (exposed for tests and the session report).
  profile.params = params

  function profile.killSeconds(ctx, mob)
    local p = params(ctx)
    local diff = (mob.level or ctx.level) - ctx.level
    local factor
    if diff >= 0 then
      factor = 1 + p.ttkPerLevelAbove * diff
    else
      factor = max(p.ttkMinFactor, 1 + p.ttkPerLevelBelow * diff)
    end
    if mob.elite then
      factor = factor * p.eliteFactor
    end
    return p.ttkEqualLevel * factor
  end

  function profile.downtimeSeconds(ctx, kills)
    return max(0, kills or 0) * params(ctx).downtimePerKill
  end

  function profile.maxSafePull(ctx, mobLevel)
    local p = params(ctx)
    if (mobLevel or ctx.level) <= ctx.level then
      return p.safePullAtOrBelow
    end
    return p.safePullAbove
  end

  function profile.canSolo(ctx, quest)
    if quest.group then
      return false
    end
    if quest.elite then
      return (quest.level or ctx.level) <= ctx.level - params(ctx).soloEliteLevelMargin
    end
    return true
  end

  function profile.rewardValue(ctx, item)
    if not item or not item.isUpgrade then
      return 0
    end
    return params(ctx).rewardMinutes[item.kind or "other"] or 0
  end

  return profile
end

LP.Profiles.Register("class", ClassBase.Make("_BASE"))
