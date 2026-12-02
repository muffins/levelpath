-- Can this character pick up this quest right now? Pure Lua: no WoW API, and no class, faction
-- or race names (the context carries bit positions; the architecture guard test enforces this).
--
-- Quests here are the data pack's normalized rows:
--   {id, requiredLevel, questLevel, requiredRaces, requiredClasses, requiredMaxLevel,
--    preQuestSingle = {ids}, preQuestGroup = {ids}, exclusiveTo = {ids}, nextQuestInChain,
--    parentQuest, requiredSkill, requiredMinRep}
local _, LP = ...

local Eligibility = {}
LP.Eligibility = Eligibility

-- Reasons, in the order they are checked. Exposed so callers and tests can compare against them.
Eligibility.REASONS = {
  COMPLETED = "completed",
  IN_LOG = "in_log",
  RACE = "race",
  CLASS = "class",
  LEVEL_LOW = "level_low",
  LEVEL_HIGH = "level_high",
  PREREQ = "prereq",
  EXCLUSIVE = "exclusive",
  CHAIN_DONE = "chain_done",
  PARENT = "parent",
  SKILL = "skill",
  REPUTATION = "reputation",
}

local R = Eligibility.REASONS

local function isDoneOrActive(ctx, questId)
  return ctx.completed[questId] or ctx.questLog[questId] ~= nil
end

---@return boolean eligible
---@return string|nil reason (one of Eligibility.REASONS) when not eligible
function Eligibility.Check(ctx, quest)
  local Util = LP.Util
  local id = quest.id

  if ctx.completed[id] then
    return false, R.COMPLETED
  end
  if ctx.questLog[id] then
    return false, R.IN_LOG
  end
  if not Util.MaskAllows(quest.requiredRaces, ctx.raceBit) then
    return false, R.RACE
  end
  if not Util.MaskAllows(quest.requiredClasses, ctx.classBit) then
    return false, R.CLASS
  end
  if (quest.requiredLevel or 0) > ctx.level then
    return false, R.LEVEL_LOW
  end
  if (quest.requiredMaxLevel or 0) > 0 and ctx.level > quest.requiredMaxLevel then
    return false, R.LEVEL_HIGH
  end

  -- preQuestSingle: any one of these must be completed.
  local single = quest.preQuestSingle
  if single and #single > 0 then
    local any = false
    for _, pre in ipairs(single) do
      if ctx.completed[pre] then
        any = true
        break
      end
    end
    if not any then
      return false, R.PREREQ
    end
  end

  -- preQuestGroup: all of these must be completed.
  for _, pre in ipairs(quest.preQuestGroup or {}) do
    if not ctx.completed[pre] then
      return false, R.PREREQ
    end
  end

  for _, other in ipairs(quest.exclusiveTo or {}) do
    if isDoneOrActive(ctx, other) then
      return false, R.EXCLUSIVE
    end
  end

  -- A later quest in the chain that is active or done makes this one unavailable.
  local nextId = quest.nextQuestInChain
  if nextId and nextId > 0 and isDoneOrActive(ctx, nextId) then
    return false, R.CHAIN_DONE
  end

  local parent = quest.parentQuest
  if parent and parent > 0 and not ctx.questLog[parent] then
    return false, R.PARENT
  end

  -- Professions and reputation are not tracked yet: be conservative and treat these as unavailable.
  if quest.requiredSkill then
    return false, R.SKILL
  end
  if quest.requiredMinRep then
    return false, R.REPUTATION
  end

  return true, nil
end

---Filter a list of quests down to the eligible ones, preserving order.
function Eligibility.Filter(ctx, quests)
  local out = {}
  for _, quest in ipairs(quests) do
    if Eligibility.Check(ctx, quest) then
      out[#out + 1] = quest
    end
  end
  return out
end
