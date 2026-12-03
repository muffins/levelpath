-- Turns a set of quests into an ordered list of steps (accept, objectives, turn in) that respects
-- quest rules and keeps walking short, then groups the steps into stops the way a written guide reads:
-- "at the camp: turn in A, accept B and C; go kill boars for B and C; back at the camp: turn in B, C".
-- Pure Lua: no WoW API, no class or faction names.
--
-- Ordering rules (a step may only come after all of its predecessors):
--   ACCEPT q  ->  OBJECTIVE q  ->  TURNIN q
--   TURNIN p  ->  ACCEPT q      when p is a prerequisite of q and both are in the route
-- and the quest log never holds more quests than it can (the log cap). The cap is what makes a route
-- head back to town for turn-ins part way through a zone instead of carrying everything to the end.
--
-- Ordering method: nearest-neighbor among steps that are ready, then improvement passes (reverse a
-- segment, or move one step) that are kept only when they shorten the walk and break no rule.
local _, LP = ...

local Route = {}
LP.Route = Route

Route.KINDS = { ACCEPT = "ACCEPT", OBJECTIVE = "OBJECTIVE", TURNIN = "TURNIN", GOTO = "GOTO", GRIND = "GRIND" }
local K = Route.KINDS
local KIND_ORDER = { ACCEPT = 1, OBJECTIVE = 2, TURNIN = 3 }
local QUEST_KINDS = { ACCEPT = true, OBJECTIVE = true, TURNIN = true }

-- Change in quests held by the log when a step is done.
local LOG_DELTA = { ACCEPT = 1, TURNIN = -1 }

Route.DEFAULTS = {
  maxImprovementPasses = 25,
  chainDepth = 3, -- how many quests deep to follow chains unlocked by chosen quests
  townStopYards = 60, -- accepts and turn-ins this close together are one stop
  fieldStopYards = 250, -- objective areas this close together are one stop
  levelLegs = 2, -- after the first leg, add up to this many legs of quests that open at a level reached on the way
  legQuests = 6, -- at most this many new quests per extra leg
}

-- Selection -----------------------------------------------------------------------------------------

---A view of `completed` with extra IDs on top, without copying the (thousands of) real entries.
local function completedPlus(completed, extra)
  return setmetatable(extra, { __index = completed })
end

---Add follow-up quests in `zone` that the chosen quests unlock, if they are worth doing.
---@param chosen number[] quest IDs already chosen (order kept)
---@param minRate number XP per second a follow-up must beat (usually the zone's grind rate)
---@return number[] chosen plus unlocked follow-ups, in order of discovery
function Route.ExpandChains(ctx, world, profiles, zone, chosen, minRate, opts)
  local depth = (opts and opts.chainDepth) or Route.DEFAULTS.chainDepth
  local selected, out = {}, {}
  for _, id in ipairs(chosen) do
    if not selected[id] then
      selected[id] = true
      out[#out + 1] = id
    end
  end
  local scorerOpts = { maxLevelAbove = LP.ZoneScorer.DEFAULTS.maxLevelAbove }
  for _ = 1, depth do
    -- Pretend everything selected so far has been turned in.
    local extra = {}
    for id in pairs(selected) do
      extra[id] = true
    end
    local future = LP.Util.ShallowCopy(ctx)
    future.completed = completedPlus(ctx.completed, extra)
    future.questLog = {}
    for questId, entry in pairs(ctx.questLog) do
      if not selected[questId] then
        future.questLog[questId] = entry
      end
    end
    local added = false
    for _, id in ipairs(world.questIds) do
      local q = world.quests[id]
      if not selected[id] and q.zoneId == zone and not ctx.questLog[id] and not ctx.completed[id] then
        local unlockedByUs = false
        for _, list in ipairs({ q.preQuestSingle or {}, q.preQuestGroup or {} }) do
          for _, pre in ipairs(list) do
            if selected[pre] and not ctx.completed[pre] then
              unlockedByUs = true
            end
          end
        end
        if unlockedByUs and LP.ZoneScorer.Consider(future, world, profiles, q, scorerOpts) then
          local est = LP.QuestEstimate.Estimate(future, world, profiles, q)
          if est.points.giver and est.points.finisher and est.rate > minRate then
            selected[id] = true
            out[#out + 1] = id
            added = true
          end
        end
      end
    end
    if not added then
      break
    end
  end
  return out
end

-- Steps and rules -----------------------------------------------------------------------------------

local function hasObjectives(quest)
  return #(quest.killNpcs or {}) + #(quest.collectItems or {}) + #(quest.useObjects or {})
    + #(quest.killCreditNpcs or {}) > 0
end

local function firstEntity(world, npcs, objects)
  for _, id in ipairs(npcs or {}) do
    if world.npcs[id] and world.npcs[id].center then
      return "npc", id, world.npcs[id].center
    end
  end
  for _, id in ipairs(objects or {}) do
    if world.objects[id] and world.objects[id].center then
      return "object", id, world.objects[id].center
    end
  end
  return nil, nil, nil
end

---The steps a quest still needs, given the quest log.
function Route.QuestSteps(ctx, world, questId)
  local quest = world.quests[questId]
  local entry = ctx.questLog[questId]
  local steps = {}
  local function add(kind, targetKind, targetId, point)
    steps[#steps + 1] = {
      kind = kind, quest = questId, key = kind .. ":" .. questId,
      targetKind = targetKind, targetId = targetId, point = point,
    }
  end
  if not entry then
    local tk, tid, p = firstEntity(world, quest.startNpcs, quest.startObjects)
    add(K.ACCEPT, tk, tid, p)
  end
  if not (entry and entry.complete) and hasObjectives(quest) then
    local points = LP.QuestEstimate.Points(world, quest)
    add(K.OBJECTIVE, nil, nil, points.objective)
  end
  local tk, tid, p = firstEntity(world, quest.endNpcs, quest.endObjects)
  add(K.TURNIN, tk, tid, p)
  return steps
end

---Predecessor keys for each step key.
function Route.Rules(ctx, world, steps)
  local keys, inRoute = {}, {}
  for _, s in ipairs(steps) do
    keys[s.key] = true
    inRoute[s.quest] = true
  end
  local preds = {}
  for _, s in ipairs(steps) do
    local list = {}
    local q = s.quest
    if s.kind == K.OBJECTIVE and keys["ACCEPT:" .. q] then
      list[#list + 1] = "ACCEPT:" .. q
    elseif s.kind == K.TURNIN then
      if keys["OBJECTIVE:" .. q] then
        list[#list + 1] = "OBJECTIVE:" .. q
      elseif keys["ACCEPT:" .. q] then
        list[#list + 1] = "ACCEPT:" .. q
      end
    elseif s.kind == K.ACCEPT then
      local quest = world.quests[q]
      for _, pre in ipairs(quest.preQuestSingle or {}) do
        if inRoute[pre] and not ctx.completed[pre] then
          list[#list + 1] = "TURNIN:" .. pre
        end
      end
      for _, pre in ipairs(quest.preQuestGroup or {}) do
        if inRoute[pre] and not ctx.completed[pre] then
          list[#list + 1] = "TURNIN:" .. pre
        end
      end
    end
    preds[s.key] = list
  end
  return preds
end

---True when every step comes after its predecessors.
function Route.IsValid(order, preds)
  local pos = {}
  for i, s in ipairs(order) do
    pos[s.key] = i
  end
  for i, s in ipairs(order) do
    for _, p in ipairs(preds[s.key] or {}) do
      if pos[p] and pos[p] > i then
        return false
      end
    end
  end
  return true
end

---How many accepts would overfill the quest log (0 when the order respects the cap).
---@param cap number|nil quests the log holds; nil means no limit
---@param held number|nil quests in the log before the first step
function Route.CapViolations(order, cap, held)
  if not cap then
    return 0
  end
  local count, violations = held or 0, 0
  for _, s in ipairs(order) do
    count = count + (LOG_DELTA[s.kind] or 0)
    if s.kind == K.ACCEPT and count > cap then
      violations = violations + 1
    end
  end
  return violations
end

-- Ordering ------------------------------------------------------------------------------------------

local function travel(world, a, b, geo)
  if not a or not b then
    return 0 -- a step without a known location adds no walking (it is ordered by the rules only)
  end
  return LP.Geography.TravelSeconds(world, a, b, geo)
end

---Total walking seconds from `start` through every step.
function Route.Cost(world, start, order, geo)
  local total, last = 0, start
  for _, s in ipairs(order) do
    total = total + travel(world, last, s.point, geo)
    last = s.point or last
  end
  return total
end

local function stepLess(a, b)
  if KIND_ORDER[a.kind] ~= KIND_ORDER[b.kind] then
    return (KIND_ORDER[a.kind] or 9) < (KIND_ORDER[b.kind] or 9)
  end
  return a.quest < b.quest
end

---Greedy order: always the nearest step whose predecessors are done. With a log cap, an accept is
---only ready while the log has room, unless nothing else is ready (then the cap is exceeded rather
---than giving up; the improvement passes try to remove such violations).
---@param limits {cap: number|nil, held: number|nil}|nil
function Route.NearestNeighbor(world, start, steps, preds, geo, limits)
  local cap, held = limits and limits.cap, limits and limits.held or 0
  local remaining, placed, order = {}, {}, {}
  for _, s in ipairs(steps) do
    remaining[#remaining + 1] = s
  end
  local here = start
  while #remaining > 0 do
    local bestIndex, bestCost
    local overflowIndex, overflowCost
    for i, s in ipairs(remaining) do
      local ready = true
      for _, p in ipairs(preds[s.key] or {}) do
        if not placed[p] then
          ready = false
          break
        end
      end
      if ready then
        local c = travel(world, here, s.point, geo)
        local full = cap and s.kind == K.ACCEPT and held + 1 > cap
        if full then
          local tie = overflowCost and math.abs(c - overflowCost) <= 1e-9
          if not overflowCost or c < overflowCost - 1e-9 or (tie and stepLess(s, remaining[overflowIndex])) then
            overflowIndex, overflowCost = i, c
          end
        else
          local tie = bestCost and math.abs(c - bestCost) <= 1e-9
          if not bestCost or c < bestCost - 1e-9 or (tie and stepLess(s, remaining[bestIndex])) then
            bestIndex, bestCost = i, c
          end
        end
      end
    end
    bestIndex = bestIndex or overflowIndex
    if not bestIndex then
      error("route rules contain a cycle", 2)
    end
    local s = table.remove(remaining, bestIndex)
    order[#order + 1] = s
    placed[s.key] = true
    held = held + (LOG_DELTA[s.kind] or 0)
    here = s.point or here
  end
  return order
end

---Improve an order with segment reversals and single-step moves that keep every rule.
---Distances are computed once into a matrix and candidates are scored in place, so a pass does no
---table allocation except when it keeps an improvement.
---@param limits {cap: number|nil, held: number|nil}|nil quest-log cap; never made worse
---@return table order, number walkingSeconds
function Route.Improve(world, start, order, preds, geo, maxPasses, checkpoint, limits)
  local n = #order
  if n < 2 then
    return order, Route.Cost(world, start, order, geo)
  end
  local cap, held0 = limits and limits.cap, limits and limits.held or 0

  -- Steps are referred to by their index in `order` (their id) from here on.
  local point, delta, idOfKey = {}, {}, {}
  for id, s in ipairs(order) do
    point[id] = s.point
    delta[id] = LOG_DELTA[s.kind] or 0
    idOfKey[s.key] = id
  end
  -- mustPrecede[a][b]: step a has to come before step b.
  local mustPrecede = {}
  for id = 1, n do
    mustPrecede[id] = {}
  end
  for id, s in ipairs(order) do
    for _, key in ipairs(preds[s.key] or {}) do
      local p = idOfKey[key]
      if p then
        mustPrecede[p][id] = true
      end
    end
  end
  -- Travel is symmetric, so fill both halves from one computation.
  local fromStart, dist = {}, {}
  for a = 1, n do
    fromStart[a] = travel(world, start, point[a], geo)
    dist[a] = {}
  end
  for a = 1, n do
    if checkpoint then checkpoint() end
    for b = a + 1, n do
      local c = travel(world, point[a], point[b], geo)
      dist[a][b], dist[b][a] = c, c
    end
  end

  local cur = {}
  for k = 1, n do
    cur[k] = k
  end

  -- Score cur with one change applied: mode 0 none, 1 reverse positions a..b, 2 move position a to b.
  local function score(mode, a, b)
    local total, last, held, violations = 0, 0, held0, 0
    for k = 1, n do
      local pos = k
      if mode == 1 then
        if k >= a and k <= b then pos = a + b - k end
      elseif mode == 2 then
        if a < b then
          if k >= a and k < b then pos = k + 1 elseif k == b then pos = a end
        else
          if k == b then pos = a elseif k > b and k <= a then pos = k - 1 end
        end
      end
      local id = cur[pos]
      if point[id] then
        total = total + (last == 0 and fromStart[id] or dist[last][id])
        last = id
      end
      if cap then
        held = held + delta[id]
        if delta[id] > 0 and held > cap then
          violations = violations + 1
        end
      end
    end
    return total, violations
  end

  local function apply(mode, a, b)
    local nextOrder = {}
    if mode == 1 then
      for k = 1, n do
        nextOrder[k] = (k >= a and k <= b) and cur[a + b - k] or cur[k]
      end
    else
      for k = 1, n do
        if k ~= a then nextOrder[#nextOrder + 1] = cur[k] end
      end
      table.insert(nextOrder, b, cur[a])
    end
    cur = nextOrder
  end

  local bestCost, bestViolations = score(0)
  local function better(c, v)
    return v < bestViolations or (v == bestViolations and c < bestCost - 1e-6)
  end

  for _ = 1, maxPasses or Route.DEFAULTS.maxImprovementPasses do
    local improved = false
    -- Reversals: reversing a..b flips the order of every pair inside it, so it is only allowed when
    -- no rule links two steps of the segment. Growing b one step at a time, the first such link
    -- rules out this b and every larger one.
    for a = 1, n - 1 do
      if checkpoint then checkpoint() end
      for b = a + 1, n do
        local newcomer, linked = cur[b], false
        for k = a, b - 1 do
          if mustPrecede[cur[k]][newcomer] then
            linked = true
            break
          end
        end
        if linked then
          break
        end
        local c, v = score(1, a, b)
        if better(c, v) then
          apply(1, a, b)
          bestCost, bestViolations, improved = c, v, true
        end
      end
    end
    -- Moves: moving a step earlier jumps it over steps that may have to come first; moving it later
    -- jumps it over steps that may have to come after it.
    for from = 1, n do
      if checkpoint then checkpoint() end
      for to = 1, n do
        if to ~= from then
          local s, allowed = cur[from], true
          if to < from then
            for k = to, from - 1 do
              if mustPrecede[cur[k]][s] then allowed = false break end
            end
          else
            for k = from + 1, to do
              if mustPrecede[s][cur[k]] then allowed = false break end
            end
          end
          if allowed then
            local c, v = score(2, from, to)
            if better(c, v) then
              apply(2, from, to)
              bestCost, bestViolations, improved = c, v, true
            end
          end
        end
      end
    end
    if not improved then
      break
    end
  end

  local best = {}
  for k = 1, n do
    best[k] = order[cur[k]]
  end
  return best, bestCost
end

---Order the steps for a set of quests.
---@param opts {geo, checkpoint, maxImprovementPasses, cap: number|nil, held: number|nil}|nil
---@return table steps, number walkingSeconds, number heldAtEnd
function Route.Order(ctx, world, questIds, start, opts)
  opts = opts or {}
  local geo = opts.geo or LP.Geography.Options()
  local steps = {}
  for _, id in ipairs(questIds) do
    for _, s in ipairs(Route.QuestSteps(ctx, world, id)) do
      steps[#steps + 1] = s
    end
  end
  local limits = { cap = opts.cap, held = opts.held or 0 }
  local preds = Route.Rules(ctx, world, steps)
  local order = Route.NearestNeighbor(world, start, steps, preds, geo, limits)
  local best, cost = Route.Improve(world, start, order, preds, geo, opts.maxImprovementPasses, opts.checkpoint, limits)
  local held = limits.held
  for _, s in ipairs(best) do
    held = held + (LOG_DELTA[s.kind] or 0)
  end
  return best, cost, held
end

-- Stops ---------------------------------------------------------------------------------------------

local STOP_KIND = { ACCEPT = "town", TURNIN = "town", OBJECTIVE = "field", GOTO = "travel", GRIND = "grind" }
Route.STOP_KINDS = { TOWN = "town", FIELD = "field", TRAVEL = "travel", GRIND = "grind" }

---Group consecutive steps into stops: accepts and turn-ins at one place, objectives in one area,
---travel, grinding. Sets step.stop on every step.
---@return table stops list of {kind, point, first, last} (first/last are step indexes)
function Route.Group(world, steps, opts)
  local o = opts or {}
  local geo = o.geo or LP.Geography.DEFAULTS
  local radius = {
    town = o.townStopYards or Route.DEFAULTS.townStopYards,
    field = o.fieldStopYards or Route.DEFAULTS.fieldStopYards,
  }
  local stops = {}
  for i, s in ipairs(steps) do
    local kind = STOP_KIND[s.kind] or "field"
    local cur = stops[#stops]
    local joins = cur ~= nil and cur.kind == kind and radius[kind] ~= nil
    if joins and s.point and cur.point then
      local d = LP.Geography.Distance(world, cur.point, s.point, geo)
      joins = d ~= nil and d <= radius[kind]
    end
    if joins then
      cur.last = i
      cur.point = cur.point or s.point
    else
      stops[#stops + 1] = { kind = kind, point = s.point, first = i, last = i }
    end
    s.stop = #stops
  end
  return stops
end

-- Level legs ----------------------------------------------------------------------------------------

---Quests in `zone` that open up once the character reaches `state.level` with everything in
---`inRoute` turned in, and that beat `minRate` there. Quests already open now are left out: the zone
---scorer has had its say on those.
---@return number[] quest IDs, best first
---@return number level the highest required level among them (the gate)
function Route.LevelLeg(ctx, world, profiles, zone, inRoute, state, minRate, opts)
  local limit = (opts and opts.legQuests) or Route.DEFAULTS.legQuests
  local extra = {}
  for id in pairs(inRoute) do
    extra[id] = true
  end
  local future = LP.Util.ShallowCopy(ctx)
  future.level, future.xp = state.level, state.xp
  future.completed = completedPlus(ctx.completed, extra)
  future.questLog = {}
  local scorerOpts = { maxLevelAbove = LP.ZoneScorer.DEFAULTS.maxLevelAbove }
  local picks = {}
  for _, id in ipairs(world.questIds) do
    local q = world.quests[id]
    if q.zoneId == zone and not inRoute[id] and not ctx.completed[id] and not ctx.questLog[id]
      and LP.ZoneScorer.Consider(future, world, profiles, q, scorerOpts)
      and not LP.ZoneScorer.Consider(ctx, world, profiles, q, scorerOpts) then
      local est = LP.QuestEstimate.Estimate(future, world, profiles, q)
      if est.points.giver and est.points.finisher and est.rate > minRate then
        picks[#picks + 1] = est
      end
    end
  end
  table.sort(picks, function(a, b)
    if a.rate ~= b.rate then
      return a.rate > b.rate
    end
    return a.id < b.id
  end)
  -- The gate is the level each quest opens at: its required level, or the level at which it stops
  -- being too far above you (the scorer's maxLevelAbove), whichever is higher.
  local ids, gate = {}, 0
  for i = 1, math.min(limit, #picks) do
    local q = world.quests[picks[i].id]
    ids[i] = q.id
    gate = math.max(gate, q.requiredLevel or 0, (q.questLevel or 0) - scorerOpts.maxLevelAbove)
  end
  return ids, gate
end

-- Whole plan ----------------------------------------------------------------------------------------

---Build the full step list from zone advice.
---
---The first leg is the zone's chosen quests. The simulator then predicts the level after it; quests
---that open at that level are added as another leg, behind a "reach level N" step (already done,
---and so invisible, when the prediction holds). The plan records the XP it expects after each step
---(`expect`, from `start`) so the guide can tell when the character drifts away from it.
---@param input {currentZone, targetZone, quests: number[], finishFirst: number[]|nil, start: table|nil,
---              grindRate: number|nil, grindPoint: table|nil, hub: table|nil, logCap: number|nil,
---              observedXp: table|nil}
---@return table plan {zone, steps, stops, walkingSeconds, level, start, expect, untilLevel}
function Route.Build(ctx, world, profiles, input, opts)
  opts = opts or {}
  local geo = opts.geo or LP.Geography.Options()
  local all, walking = {}, 0
  local here = input.start
  local cap = input.logCap
  local held = LP.Util.Count(ctx.questLog)

  if input.finishFirst and #input.finishFirst > 0 then
    local steps, cost, after = Route.Order(ctx, world, input.finishFirst, here,
      { geo = geo, checkpoint = opts.checkpoint, cap = cap, held = held })
    for _, s in ipairs(steps) do
      all[#all + 1] = s
      here = s.point or here
    end
    walking, held = walking + cost, after
  end

  local quests = Route.ExpandChains(ctx, world, profiles, input.targetZone, input.quests, input.grindRate or 0, opts)
  local skipFirst = LP.Util.ToSet(input.finishFirst)
  local remaining = {}
  for _, id in ipairs(quests) do
    if not skipFirst[id] then
      remaining[#remaining + 1] = id
    end
  end

  if input.targetZone ~= input.currentZone then
    local arrival = input.hub
    all[#all + 1] = {
      kind = K.GOTO, key = "GOTO:" .. tostring(input.targetZone), zone = input.targetZone, point = arrival,
    }
    walking = walking + travel(world, here, arrival, geo)
    here = arrival or here
  end

  local steps, cost
  steps, cost, held = Route.Order(ctx, world, remaining, here,
    { geo = geo, checkpoint = opts.checkpoint, cap = cap, held = held })
  for _, s in ipairs(steps) do
    all[#all + 1] = s
    here = s.point or here
  end
  walking = walking + cost

  -- Further legs: quests that open at the levels this route reaches.
  local Sim = LP.Simulator
  local simOpts = { observed = input.observedXp }
  local inRoute = {}
  for _, s in ipairs(all) do
    if s.quest then
      inRoute[s.quest] = true
    end
  end
  local legStart = ctx.level
  local maxLegs = opts.levelLegs or Route.DEFAULTS.levelLegs
  for _ = 1, maxLegs do
    local predicted = Sim.Walk(ctx, world, profiles, all, simOpts)
    if predicted.level <= legStart then
      break
    end
    local ids, gate = Route.LevelLeg(ctx, world, profiles, input.targetZone, inRoute, predicted,
      input.grindRate or 0, opts)
    if #ids == 0 then
      break
    end
    if gate > ctx.level then
      all[#all + 1] = { kind = K.GRIND, key = "LEVEL:" .. gate, zone = input.targetZone, point = here,
                        untilLevel = gate, gate = true }
    end
    local legSteps, legCost
    legSteps, legCost, held = Route.Order(ctx, world, ids, here,
      { geo = geo, checkpoint = opts.checkpoint, cap = cap, held = held })
    for _, s in ipairs(legSteps) do
      all[#all + 1] = s
      here = s.point or here
      inRoute[s.quest] = true
    end
    walking = walking + legCost
    legStart = predicted.level
  end

  local untilLevel = ctx.level + 1
  if (input.grindRate or 0) > 0 then
    untilLevel = math.max(untilLevel, Sim.Walk(ctx, world, profiles, all, simOpts).level + 1)
    all[#all + 1] = { kind = K.GRIND, key = "GRIND:" .. untilLevel, zone = input.targetZone,
                      point = input.grindPoint, untilLevel = untilLevel }
  end

  local final = Sim.Walk(ctx, world, profiles, all, simOpts)
  local expect = {}
  for i, a in ipairs(final.after) do
    expect[i] = a.gained
  end
  return {
    zone = input.targetZone,
    steps = all,
    stops = Route.Group(world, all, { geo = geo }),
    walkingSeconds = walking,
    level = ctx.level,
    untilLevel = final.level,
    start = { level = ctx.level, xp = ctx.xp or 0, xpMax = ctx.xpMax },
    expect = expect,
  }
end

-- Saved routes --------------------------------------------------------------------------------------

local function isPoint(p)
  return type(p) == "table" and type(p.zone) == "number" and type(p.x) == "number" and type(p.y) == "number"
end

---Check a route read back from SavedVariables (which any addon or a hand edit can change) before
---trusting it. Returns false with a reason instead of raising.
---@return boolean ok, string|nil reason
function Route.IsWellFormed(route)
  if type(route) ~= "table" then
    return false, "not a table"
  end
  if type(route.steps) ~= "table" or type(route.level) ~= "number" then
    return false, "missing steps or level"
  end
  if route.skipped ~= nil and type(route.skipped) ~= "table" then
    return false, "skipped is not a table"
  end
  for i, s in ipairs(route.steps) do
    if type(s) ~= "table" or type(s.key) ~= "string" or not K[s.kind] then
      return false, "step " .. i .. " is malformed"
    end
    if QUEST_KINDS[s.kind] and type(s.quest) ~= "number" then
      return false, "step " .. i .. " has no quest"
    end
    if s.kind == K.GRIND and type(s.untilLevel) ~= "number" then
      return false, "step " .. i .. " has no target level"
    end
    if s.point ~= nil and not isPoint(s.point) then
      return false, "step " .. i .. " has a bad point"
    end
  end
  if #route.steps ~= LP.Util.Count(route.steps) then
    return false, "steps is not a list"
  end
  -- Expectations are optional (routes from before the simulator have none) but must fit when present.
  if route.start ~= nil or route.expect ~= nil then
    local start, expect = route.start, route.expect
    if type(start) ~= "table" or type(start.level) ~= "number" or type(start.xp) ~= "number" then
      return false, "bad start"
    end
    if type(expect) ~= "table" or #expect ~= #route.steps then
      return false, "expectations do not match the steps"
    end
    for i = 1, #expect do
      if type(expect[i]) ~= "number" then
        return false, "expectation " .. i .. " is not a number"
      end
    end
  end
  return true, nil
end
