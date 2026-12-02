-- Turns a set of quests into an ordered list of steps (accept, objectives, turn in) that respects
-- quest rules and keeps walking short. Pure Lua: no WoW API, no class or faction names.
--
-- Ordering rules (a step may only come after all of its predecessors):
--   ACCEPT q  ->  OBJECTIVE q  ->  TURNIN q
--   TURNIN p  ->  ACCEPT q      when p is a prerequisite of q and both are in the route
-- Ordering method: nearest-neighbor among steps whose predecessors are done, then improvement passes
-- (reverse a segment, or move one step) that are kept only when they shorten the walk and break no rule.
local _, LP = ...

local Route = {}
LP.Route = Route

Route.KINDS = { ACCEPT = "ACCEPT", OBJECTIVE = "OBJECTIVE", TURNIN = "TURNIN", GOTO = "GOTO", GRIND = "GRIND" }
local K = Route.KINDS
local KIND_ORDER = { ACCEPT = 1, OBJECTIVE = 2, TURNIN = 3 }

Route.DEFAULTS = {
  maxImprovementPasses = 25,
  chainDepth = 3, -- how many quests deep to follow chains unlocked by chosen quests
}

-- Selection -----------------------------------------------------------------------------------------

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
    local future = LP.Util.ShallowCopy(ctx)
    future.completed = LP.Util.ShallowCopy(ctx.completed)
    future.questLog = {}
    for id in pairs(selected) do
      future.completed[id] = true
    end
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

function Route.NearestNeighbor(world, start, steps, preds, geo)
  local remaining, placed, order = {}, {}, {}
  for _, s in ipairs(steps) do
    remaining[#remaining + 1] = s
  end
  local here = start
  while #remaining > 0 do
    local bestIndex, bestCost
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
        local tie = bestCost and math.abs(c - bestCost) <= 1e-9
        if not bestCost or c < bestCost - 1e-9 or (tie and stepLess(s, remaining[bestIndex])) then
          bestIndex, bestCost = i, c
        end
      end
    end
    if not bestIndex then
      error("route rules contain a cycle", 2)
    end
    local s = table.remove(remaining, bestIndex)
    order[#order + 1] = s
    placed[s.key] = true
    here = s.point or here
  end
  return order
end

local function reversed(order, i, j)
  local out = {}
  for k = 1, i - 1 do out[#out + 1] = order[k] end
  for k = j, i, -1 do out[#out + 1] = order[k] end
  for k = j + 1, #order do out[#out + 1] = order[k] end
  return out
end

local function moved(order, from, to)
  local out = {}
  for k = 1, #order do
    if k ~= from then out[#out + 1] = order[k] end
  end
  table.insert(out, to, order[from])
  return out
end

---Improve an order with segment reversals and single-step moves that keep every rule.
function Route.Improve(world, start, order, preds, geo, maxPasses, checkpoint)
  local best = order
  local bestCost = Route.Cost(world, start, best, geo)
  for _ = 1, maxPasses or Route.DEFAULTS.maxImprovementPasses do
    local improved = false
    local n = #best
    for i = 1, n - 1 do
      if checkpoint then checkpoint() end
      for j = i + 1, n do
        local candidate = reversed(best, i, j)
        if Route.IsValid(candidate, preds) then
          local c = Route.Cost(world, start, candidate, geo)
          if c < bestCost - 1e-6 then
            best, bestCost, improved = candidate, c, true
          end
        end
      end
    end
    for from = 1, n do
      if checkpoint then checkpoint() end
      for to = 1, n do
        if to ~= from then
          local candidate = moved(best, from, to)
          if Route.IsValid(candidate, preds) then
            local c = Route.Cost(world, start, candidate, geo)
            if c < bestCost - 1e-6 then
              best, bestCost, improved = candidate, c, true
            end
          end
        end
      end
    end
    if not improved then
      break
    end
  end
  return best, bestCost
end

---Order the steps for a set of quests.
---@return table steps, number walkingSeconds
function Route.Order(ctx, world, questIds, start, opts)
  opts = opts or {}
  local geo = opts.geo or LP.Geography.Options()
  local steps = {}
  for _, id in ipairs(questIds) do
    for _, s in ipairs(Route.QuestSteps(ctx, world, id)) do
      steps[#steps + 1] = s
    end
  end
  local preds = Route.Rules(ctx, world, steps)
  local order = Route.NearestNeighbor(world, start, steps, preds, geo)
  return Route.Improve(world, start, order, preds, geo, opts.maxImprovementPasses, opts.checkpoint)
end

-- Whole plan ----------------------------------------------------------------------------------------

---Build the full step list from zone advice.
---@param input {currentZone, targetZone, quests: number[], finishFirst: number[]|nil, start: table|nil,
---              grindRate: number|nil, grindPoint: table|nil, hub: table|nil}
---@return table plan {zone, steps, walkingSeconds}
function Route.Build(ctx, world, profiles, input, opts)
  opts = opts or {}
  local geo = opts.geo or LP.Geography.Options()
  local all, walking = {}, 0
  local here = input.start

  if input.finishFirst and #input.finishFirst > 0 then
    local steps, cost = Route.Order(ctx, world, input.finishFirst, here, { geo = geo, checkpoint = opts.checkpoint })
    for _, s in ipairs(steps) do
      all[#all + 1] = s
      here = s.point or here
    end
    walking = walking + cost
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

  local steps, cost = Route.Order(ctx, world, remaining, here, { geo = geo, checkpoint = opts.checkpoint })
  for _, s in ipairs(steps) do
    all[#all + 1] = s
  end
  walking = walking + cost

  if (input.grindRate or 0) > 0 then
    local untilLevel = ctx.level + 1
    all[#all + 1] = { kind = K.GRIND, key = "GRIND:" .. untilLevel, zone = input.targetZone,
                      point = input.grindPoint, untilLevel = untilLevel }
  end
  return { zone = input.targetZone, steps = all, walkingSeconds = walking, level = ctx.level }
end
