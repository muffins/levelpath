-- Ranks zones by estimated XP per hour and decides whether to recommend leaving the current one.
-- One rule throughout: a task is worth doing only if its XP per minute beats what you would earn
-- elsewhere, counting travel. Pure Lua: no WoW API, no class or faction names.
local _, LP = ...

local ZS = {}
LP.ZoneScorer = ZS

local floor = math.floor

ZS.DEFAULTS = {
  horizonSeconds = 3600, -- plan about an hour of play per zone
  margin = 0.20, -- recommend moving only when another zone is 20% better (stops flip-flopping)
  maxLevelAbove = 3, -- skip quests more than this many levels above you
  grindSearchSeconds = 10, -- walking between mobs when grinding
  checkpointEvery = 50, -- yield to the scheduler after this many quests
}

-- Why a quest was left out (for tests and debugging).
ZS.SKIP = {
  NOT_ELIGIBLE = "not_eligible",
  TOO_HIGH = "too_high",
  INSTANCE = "instance",
  NO_ZONE = "no_zone",
  NO_LOCATION = "no_location",
  NOT_SOLO = "not_solo",
  NO_XP = "no_xp",
}

local function options(opts)
  local o = LP.Util.Merge(ZS.DEFAULTS, opts and opts.scorer)
  o.geo = LP.Geography.Options(opts and opts.geo)
  o.estimate = LP.Util.Merge(LP.QuestEstimate.DEFAULTS, opts and opts.estimate)
  o.checkpoint = opts and opts.checkpoint or function() end
  return o
end

---The player's current point, or nil when the map is unknown.
function ZS.PlayerPoint(ctx, world)
  local zone = LP.World.ZoneForMap(world, ctx.mapId)
  if not zone then
    return nil
  end
  return { zone = zone, x = ctx.x or 50, y = ctx.y or 50 }
end

---Should this quest be considered? Routes are for playing solo, so dungeon, group and elite quests are
---left out, and so are quests well above your level, even when they are already in the log (dungeon
---quests are often picked up in town). A finished quest in the log is always considered: its turn-in
---is just a walk.
---@return boolean, string|nil reason
function ZS.Consider(ctx, world, profiles, quest, o)
  local entry = ctx.questLog[quest.id]
  if entry and entry.complete then
    return true, nil
  end
  if not entry and not LP.Eligibility.Check(ctx, quest) then
    return false, ZS.SKIP.NOT_ELIGIBLE
  end
  if (quest.questLevel or 0) > ctx.level + o.maxLevelAbove then
    return false, ZS.SKIP.TOO_HIGH
  end
  local zone = quest.zoneId
  if not zone or zone == 0 then
    return false, ZS.SKIP.NO_ZONE
  end
  if quest.inInstance or (world.zones[zone] and world.zones[zone].instance)
    or LP.QuestEstimate.NeedsInstance(world, quest) then
    return false, ZS.SKIP.INSTANCE
  end
  local soloQuest = { level = quest.questLevel, elite = LP.QuestEstimate.HasEliteTarget(world, quest) }
  if not profiles.class.canSolo(ctx, soloQuest) then
    return false, ZS.SKIP.NOT_SOLO
  end
  return true, nil
end

---Estimates for every quest worth considering, grouped by zone.
---@return table byZone [zone] = {estimate, ...}
---@return table skipped [questId] = reason
function ZS.Candidates(ctx, world, profiles, opts)
  local o = opts and opts._merged and opts or options(opts)
  local byZone, skipped = {}, {}
  local from = ZS.PlayerPoint(ctx, world)
  local estimateOpts = { from = from, geo = o.geo, estimate = o.estimate }
  for i, id in ipairs(world.questIds) do
    if i % o.checkpointEvery == 0 then
      o.checkpoint()
    end
    local quest = world.quests[id]
    local ok, reason = ZS.Consider(ctx, world, profiles, quest, o)
    if ok then
      local est = LP.QuestEstimate.Estimate(ctx, world, profiles, quest, estimateOpts)
      local hasLocation = est.points.giver or est.inLog
      if not hasLocation or not est.points.finisher then
        skipped[id] = ZS.SKIP.NO_LOCATION
      elseif est.xp <= 0 then
        skipped[id] = ZS.SKIP.NO_XP
      else
        local zone = quest.zoneId
        byZone[zone] = byZone[zone] or {}
        table.insert(byZone[zone], est)
      end
    else
      skipped[id] = reason
    end
  end
  return byZone, skipped
end

---Best XP per second from grinding the zone's quest mobs (non-elite, not gray).
---@return number rate XP per second
---@return table|nil point where that mob stands
function ZS.GrindRate(ctx, world, profiles, zone, o)
  local best, bestPoint = 0, nil
  for _, id in ipairs(world.npcsByZone and world.npcsByZone[zone] or {}) do
    local npc = world.npcs[id]
    -- Only hostile, non-elite mobs: friendlyTo is set for NPCs friendly to either faction (quest givers).
    if not npc.friendlyTo and (npc.minLevel or 0) > 0 and (npc.rank or 0) == 0 then
      local level = ((npc.minLevel or 0) + (npc.maxLevel or npc.minLevel)) / 2
      local xp = profiles.version.mobXP(ctx.level, level, { maxLevel = ctx.maxLevel })
      if xp > 0 then
        local seconds = profiles.class.killSeconds(ctx, { level = level })
          + profiles.class.downtimeSeconds(ctx, 1) + o.grindSearchSeconds
        if xp / seconds > best then
          best, bestPoint = xp / seconds, npc.center
        end
      end
    end
  end
  return best, bestPoint
end

---Fill one horizon of play in a zone with its best quests, then grinding.
---@return table {zone, xp, seconds, rate (XP/hour), quests = {ids}, grindRate (XP/second), hub}
function ZS.ScoreZone(ctx, world, profiles, zone, estimates, o)
  local sorted = {}
  for i, est in ipairs(estimates) do
    sorted[i] = est
  end
  table.sort(sorted, function(a, b)
    if a.rate ~= b.rate then
      return a.rate > b.rate
    end
    return a.id < b.id
  end)

  local grindRate, grindPoint = ZS.GrindRate(ctx, world, profiles, zone, o)
  local xp, seconds, chosen, givers = 0, 0, {}, {}
  for _, est in ipairs(sorted) do
    if seconds >= o.horizonSeconds or est.rate <= grindRate then
      break
    end
    xp, seconds = xp + est.xp, seconds + est.seconds
    chosen[#chosen + 1] = est.id
    givers[#givers + 1] = est.inLog and est.points.finisher or est.points.giver
  end
  if seconds < o.horizonSeconds and grindRate > 0 then
    xp = xp + grindRate * (o.horizonSeconds - seconds)
    seconds = o.horizonSeconds
  end
  -- Where you would head first: the chosen quests' givers; if grinding beat every quest, the best
  -- grind spot; failing that, any quest giver in the zone. Never nil while the zone has anything.
  local hub = LP.Geography.Centroid(givers)
  if not hub and grindPoint then
    hub = grindPoint
  end
  if not hub then
    for _, est in ipairs(sorted) do
      hub = est.points.giver or est.points.finisher
      if hub then
        break
      end
    end
  end
  return {
    zone = zone,
    xp = xp,
    seconds = seconds,
    rate = seconds > 0 and xp / seconds * 3600 or 0,
    quests = chosen,
    grindRate = grindRate,
    grindPoint = grindPoint,
    hub = hub,
  }
end

---Rank zones by XP per hour including the trip there.
---@param opts table|nil {scorer, geo, estimate, checkpoint}
---@return table ranking list of zone scores with travelSeconds and effectiveRate (XP/hour), best first
---@return table byZone the estimates per zone (for advice)
function ZS.Rank(ctx, world, profiles, opts)
  local o = options(opts)
  o._merged = true
  local byZone, skipped = ZS.Candidates(ctx, world, profiles, o)
  local from = ZS.PlayerPoint(ctx, world)
  local ranking = {}
  for _, zone in ipairs(LP.Util.SortedKeys(byZone)) do
    o.checkpoint()
    local score = ZS.ScoreZone(ctx, world, profiles, zone, byZone[zone], o)
    if score.xp > 0 then
      local travel = from and score.hub and LP.Geography.TravelSeconds(world, from, score.hub, o.geo)
        or o.geo.unknownSeconds
      score.travelSeconds = travel
      score.effectiveRate = score.xp / (score.seconds + travel) * 3600
      ranking[#ranking + 1] = score
    end
  end
  table.sort(ranking, function(a, b)
    if a.effectiveRate ~= b.effectiveRate then
      return a.effectiveRate > b.effectiveRate
    end
    return a.zone < b.zone
  end)
  return ranking, byZone, skipped
end

---Quests in the log that routes leave out because they need a group (dungeon or elite), sorted.
---@param skipped table [questId] = reason, from Rank or Candidates
function ZS.SkippedInLog(ctx, skipped)
  local ids = {}
  for id, reason in pairs(skipped or {}) do
    if ctx.questLog[id] and (reason == ZS.SKIP.INSTANCE or reason == ZS.SKIP.NOT_SOLO) then
      ids[#ids + 1] = id
    end
  end
  table.sort(ids)
  return ids
end

---Stay or move? Compares the current zone with the best other zone.
---@param ranking table from Rank
---@param byZone table from Rank
---@param currentZone number|nil
---@return table {action = "stay"|"move"|"none", current, best, gainPct, finishFirst = {questIds}}
function ZS.Advise(ranking, byZone, currentZone, opts)
  local margin = (opts and opts.scorer and opts.scorer.margin) or ZS.DEFAULTS.margin
  local current, best
  for _, score in ipairs(ranking) do
    if score.zone == currentZone then
      current = score
    elseif not best then
      best = score
    end
  end
  if not best then
    return { action = current and "stay" or "none", current = current, finishFirst = {} }
  end
  local currentRate = current and current.effectiveRate or 0
  if best.effectiveRate <= currentRate * (1 + margin) then
    return { action = "stay", current = current, best = best, finishFirst = {} }
  end

  -- Before leaving, finish only what beats the new zone's rate (usually nearby turn-ins).
  local finishFirst = {}
  for _, est in ipairs(currentZone and byZone[currentZone] or {}) do
    if est.inLog and est.rate * 3600 > best.effectiveRate then
      finishFirst[#finishFirst + 1] = est
    end
  end
  table.sort(finishFirst, function(a, b)
    if a.rate ~= b.rate then
      return a.rate > b.rate
    end
    return a.id < b.id
  end)
  local ids = {}
  for i, est in ipairs(finishFirst) do
    ids[i] = est.id
  end

  return {
    action = "move",
    current = current,
    best = best,
    gainPct = currentRate > 0 and floor((best.effectiveRate / currentRate - 1) * 100) or nil,
    finishFirst = ids,
  }
end
