-- How much XP a quest gives and how long it takes, for this character. Pure Lua: no WoW API, no
-- class or faction names; class behavior comes from profiles.class, XP rules from profiles.version.
--
-- Objective counts are not in the quest data (the game only reveals them once a quest is in your
-- log), so quests you have not picked up use the default counts below. These are first guesses to
-- be tuned from session reports.
local _, LP = ...

local Est = {}
LP.QuestEstimate = Est

local max = math.max

Est.DEFAULTS = {
  killsPerKillObjective = 8, -- UNVERIFIED guess
  itemsPerCollectObjective = 8, -- UNVERIFIED guess
  killsPerItem = 2, -- UNVERIFIED guess: roughly a 50% drop rate
  secondsPerObjectObjective = 30,
  secondsPerKillCreditObjective = 60,
  secondsPerEventObjective = 120, -- scripted events, escorts and explore objectives
  talkSeconds = 20, -- per accept or turn-in
  searchSecondsPerKill = 8, -- walking between mobs
}

-- QuestieDB NPC ranks: 1 elite, 2 rare elite, 3 world boss.
local ELITE_RANKS = { [1] = true, [2] = true, [3] = true }

local function npcLevel(world, npcId, fallback)
  local npc = world.npcs[npcId]
  if npc and (npc.minLevel or 0) > 0 then
    return ((npc.minLevel or 0) + (npc.maxLevel or npc.minLevel)) / 2
  end
  return fallback
end

-- cMaNGOS quest special flag 2: the objective is an exploration or a scripted event, not kills.
local EVENT_FLAG_BIT = 1

---True when the quest's "kill" objectives are really an event: the event flag is set, or the
---target is friendly to the player (QuestieDB lists the escorted or protected NPC as the creature).
function Est.IsEventQuest(world, quest)
  if LP.Util.HasBit(quest.specialFlags or 0, EVENT_FLAG_BIT) then
    return true
  end
  for _, id in ipairs(quest.killNpcs or {}) do
    local npc = world.npcs[id]
    if npc and npc.friendlyTo then
      return true
    end
  end
  return false
end

---True when any kill target of the quest is an elite.
function Est.HasEliteTarget(world, quest)
  for _, list in ipairs({ quest.killNpcs or {}, quest.killCreditNpcs or {}, quest.itemNpcs or {} }) do
    for _, id in ipairs(list) do
      local npc = world.npcs[id]
      if npc and ELITE_RANKS[npc.rank or 0] then
        return true
      end
    end
  end
  return false
end

---Where the quest starts, where its objectives are, and where it ends.
function Est.Points(world, quest)
  local Geo = LP.Geography
  local function first(kind, ids)
    for _, id in ipairs(ids or {}) do
      local p = Geo.EntityPoint(world, kind, id)
      if p then
        return p
      end
    end
    return nil
  end
  local objectivePoints = {}
  for _, id in ipairs(quest.killNpcs or {}) do
    objectivePoints[#objectivePoints + 1] = Geo.EntityPoint(world, "npc", id)
  end
  for _, id in ipairs(quest.killCreditNpcs or {}) do
    objectivePoints[#objectivePoints + 1] = Geo.EntityPoint(world, "npc", id)
  end
  for _, id in ipairs(quest.useObjects or {}) do
    objectivePoints[#objectivePoints + 1] = Geo.EntityPoint(world, "object", id)
  end
  -- Where quest items drop (from the pipeline's item sources).
  for _, id in ipairs(quest.itemNpcs or {}) do
    objectivePoints[#objectivePoints + 1] = Geo.EntityPoint(world, "npc", id)
  end
  for _, id in ipairs(quest.itemObjects or {}) do
    objectivePoints[#objectivePoints + 1] = Geo.EntityPoint(world, "object", id)
  end
  return {
    giver = first("npc", quest.startNpcs) or first("object", quest.startObjects),
    objective = Geo.Centroid(objectivePoints),
    finisher = first("npc", quest.endNpcs) or first("object", quest.endObjects),
  }
end

local function remainingUnits(logEntry)
  local units = 0
  for _, o in ipairs(logEntry.objectives or {}) do
    if not o.finished then
      units = units + max(0, (o.need or 0) - (o.done or 0))
    end
  end
  return units
end

---XP for turning the quest in at `playerLevel` (the level penalty depends on it).
function Est.TurnInXp(quest, playerLevel, version, maxLevel)
  local questLevel = quest.questLevel or playerLevel
  local xpLevel = (quest.xpLevel and quest.xpLevel > 0) and quest.xpLevel or questLevel
  return version.questXP(quest.baseXp or 0, xpLevel, playerLevel, { maxLevel = maxLevel })
end

---Estimate one quest.
---@param ctx table PlayerContext
---@param world table LP.World
---@param profiles table {class = class profile, version = version profile}
---@param quest table
---@param opts table|nil {from = player point, geo = Geo.Options(), estimate = overrides of Est.DEFAULTS}
---@return table {id, zone, xp, questXp, killXp, seconds, rate, kills, inLog, complete}
function Est.Estimate(ctx, world, profiles, quest, opts)
  opts = opts or {}
  local d = opts.estimate or Est.DEFAULTS
  local Geo = LP.Geography
  local class, version = profiles.class, profiles.version
  local points = Est.Points(world, quest)
  local logEntry = ctx.questLog[quest.id]
  local questLevel = quest.questLevel or ctx.level
  local mobLevel = questLevel
  local levelNpc = (not Est.IsEventQuest(world, quest) and quest.killNpcs and quest.killNpcs[1])
    or (quest.itemNpcs and quest.itemNpcs[1])
  if levelNpc then
    mobLevel = npcLevel(world, levelNpc, questLevel)
  end
  local mob = { level = mobLevel, elite = false }
  local perKill = class.killSeconds(ctx, mob) + class.downtimeSeconds(ctx, 1) + d.searchSecondsPerKill

  local kills, otherSeconds, path, talks
  if logEntry and logEntry.complete then
    kills, otherSeconds = 0, 0
    path = { opts.from, points.finisher }
    talks = 1
  elseif logEntry then
    local units = remainingUnits(logEntry)
    local itemOnly = #(quest.killNpcs or {}) == 0 and #(quest.collectItems or {}) > 0
    kills = itemOnly and units * d.killsPerItem or units
    otherSeconds = 0
    path = { opts.from, points.objective, points.finisher }
    talks = 1
  else
    local event = Est.IsEventQuest(world, quest)
    kills = (event and 0 or #(quest.killNpcs or {}) * d.killsPerKillObjective)
      + #(quest.collectItems or {}) * d.itemsPerCollectObjective * d.killsPerItem
    otherSeconds = #(quest.useObjects or {}) * d.secondsPerObjectObjective
      + ((#(quest.killCreditNpcs or {}) > 0) and d.secondsPerKillCreditObjective or 0)
      + (event and d.secondsPerEventObjective or 0)
    path = { points.giver, points.objective, points.finisher }
    talks = 2
  end

  local versionOpts = { maxLevel = ctx.maxLevel }
  local questXp = Est.TurnInXp(quest, ctx.level, version, ctx.maxLevel)
  local killXp = kills * version.mobXP(ctx.level, mobLevel, versionOpts)
  local seconds = Geo.PathSeconds(world, path, opts.geo) + kills * perKill + otherSeconds + talks * d.talkSeconds
  seconds = max(seconds, 1)

  return {
    id = quest.id,
    zone = quest.zoneId,
    xp = questXp + killXp,
    questXp = questXp,
    killXp = killXp,
    seconds = seconds,
    rate = (questXp + killXp) / seconds, -- XP per second
    kills = kills,
    inLog = logEntry ~= nil,
    complete = logEntry and logEntry.complete or false,
    points = points,
  }
end
