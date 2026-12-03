-- Walks a route forward and predicts the character's level and XP after every step: kill XP while
-- doing objectives, quest XP at turn-in (worked out at the level you will be by then, since the
-- penalty depends on it), and grinding up to a level. Used to
--   * plan past the next level: quests that open up at a level you will reach part way through,
--   * notice drift: XP gained outside the plan (a dungeon, a group) makes the plan stale.
-- Pure Lua: no WoW API, no class or faction names.
local _, LP = ...

local Sim = {}
LP.Simulator = Sim

local K = LP.Route.KINDS

---XP needed per level: the client's live number for the current level, then levels the addon has
---seen before (`observed`), then the version profile's table.
---@return fun(level: number): number|nil
function Sim.XpFor(ctx, profiles, observed)
  local version = profiles.version
  return function(level)
    if level >= (ctx.maxLevel or version.maxLevel) then
      return nil
    end
    if level == ctx.level and (ctx.xpMax or 0) > 0 then
      return ctx.xpMax
    end
    if observed and (observed[level] or 0) > 0 then
      return observed[level]
    end
    return version.xpToNext(level, { maxLevel = ctx.maxLevel })
  end
end

---Add XP to a {level, xp} state, levelling up as often as it covers. Stops at the level cap.
function Sim.Add(state, amount, xpFor)
  state.xp = state.xp + amount
  while true do
    local need = xpFor(state.level)
    if not need then
      state.xp = 0
      return state
    end
    if state.xp < need then
      return state
    end
    state.xp = state.xp - need
    state.level = state.level + 1
  end
end

---Total XP earned from level 1 to (level, xp). Only differences of totals are meaningful.
function Sim.Total(level, xp, xpFor)
  local total = xp
  for l = 1, level - 1 do
    total = total + (xpFor(l) or 0)
  end
  return total
end

---XP still missing to reach `level` from a state (0 if already there).
local function toLevel(state, level, xpFor)
  if state.level >= level then
    return 0
  end
  local need = (xpFor(state.level) or 0) - state.xp
  for l = state.level + 1, level - 1 do
    need = need + (xpFor(l) or 0)
  end
  return math.max(need, 0)
end

---Predict a route.
---@param opts {observed: table|nil, xpFor: function|nil}|nil
---@return table {level, xp, gained, after = {[i] = {level, xp, gained}}} gained = total XP since the start
function Sim.Walk(ctx, world, profiles, steps, opts)
  opts = opts or {}
  local xpFor = opts.xpFor or Sim.XpFor(ctx, profiles, opts.observed)
  local state = { level = ctx.level, xp = ctx.xp or 0 }
  local gained = 0
  local after = {}
  local ctxAt = {} -- a context per predicted level, for the estimator
  local function atLevel(level)
    if level == ctx.level then
      return ctx
    end
    if not ctxAt[level] then
      local c = LP.Util.ShallowCopy(ctx)
      c.level = level
      ctxAt[level] = c
    end
    return ctxAt[level]
  end

  for i, step in ipairs(steps) do
    local amount = 0
    local quest = step.quest and world.quests[step.quest]
    if step.kind == K.OBJECTIVE and quest then
      amount = LP.QuestEstimate.Estimate(atLevel(state.level), world, profiles, quest).killXp
    elseif step.kind == K.TURNIN and quest then
      amount = LP.QuestEstimate.TurnInXp(quest, state.level, profiles.version, ctx.maxLevel)
    elseif step.kind == K.GRIND and step.untilLevel then
      amount = toLevel(state, step.untilLevel, xpFor)
    end
    if amount > 0 then
      Sim.Add(state, amount, xpFor)
      gained = gained + amount
    end
    after[i] = { level = state.level, xp = state.xp, gained = gained }
  end
  return { level = state.level, xp = state.xp, gained = gained, after = after }
end

---How far ahead of the plan the character is, in XP (negative: behind).
---@param route table with start = {level, xp} and expect = {gained after each step}
---@param current number index of the current step (Progress.Current), nil when finished
function Sim.Ahead(route, ctx, xpFor, current)
  if not (route.start and route.expect) then
    return nil
  end
  -- The start level's size as the client reported it when the route was planned, so both totals
  -- count that level the same way.
  local start = route.start
  if (start.xpMax or 0) > 0 then
    local base = xpFor
    xpFor = function(level)
      if level == start.level then
        return start.xpMax
      end
      return base(level)
    end
  end
  local actual = Sim.Total(ctx.level, ctx.xp or 0, xpFor) - Sim.Total(route.start.level, route.start.xp, xpFor)
  local index = current or #route.expect
  local expected = route.expect[index] or route.expect[#route.expect] or 0
  return actual - expected
end
