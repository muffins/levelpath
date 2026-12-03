-- Profile registry. Every class, faction and game-version profile is registered here and must
-- satisfy its kind's contract; the planner only ever talks to profiles through these contracts.
-- Adding a class = one new file that calls Registry.Register("class", ...) plus a .toc line.
local _, LP = ...

local Registry = {}
LP.Profiles = Registry

---Required fields per profile kind, with their Lua types.
Registry.CONTRACTS = {
  class = {
    id = "string",
    specs = "table", -- spec tokens in talent-tab order, e.g. {"ARMS", "FURY", "PROTECTION"}
    classQuests = "table", -- quest IDs to always include
    killSeconds = "function", -- (ctx, mob{level, elite}) -> seconds to kill one mob
    downtimeSeconds = "function", -- (ctx, kills) -> seconds of eating/drinking for that many kills
    maxSafePull = "function", -- (ctx, mobLevel) -> mobs at once without dying
    canSolo = "function", -- (ctx, quest{level, elite, group}) -> boolean
    rewardValue = "function", -- (ctx, item{kind, isUpgrade}) -> minutes of leveling it is worth
  },
  faction = {
    id = "string",
    raceIds = "table",
    friendlyToken = "string", -- the letter QuestieDB uses in NPC friendlyToFaction ("A" or "H")
  },
  version = {
    id = "string",
    maxLevel = "number",
    questLogSize = "number", -- quests the log holds at once (routes never plan beyond it)
    questXP = "function", -- (baseXp, questLevel, playerLevel, opts) -> XP actually awarded
    mobXP = "function", -- (playerLevel, mobLevel, opts) -> XP per kill
    grayLevel = "function", -- (playerLevel) -> highest mob level that gives no XP
    xpToNext = "function", -- (level, opts) -> XP from level to level + 1, nil at the cap
  },
}

local registered = { class = {}, faction = {}, version = {} }

---Check a profile against its kind's contract.
---@return boolean ok
---@return string[] errors
function Registry.Validate(kind, profile)
  local contract = Registry.CONTRACTS[kind]
  if not contract then
    return false, { "unknown profile kind: " .. tostring(kind) }
  end
  if type(profile) ~= "table" then
    return false, { "profile must be a table" }
  end
  local errors = {}
  local fields = LP.Util.SortedKeys(contract)
  for _, field in ipairs(fields) do
    local actual = type(profile[field])
    if actual ~= contract[field] then
      errors[#errors + 1] = string.format("%s.%s: expected %s, got %s",
        tostring(profile.id), field, contract[field], actual)
    end
  end
  return #errors == 0, errors
end

---Register a profile; raises on a contract violation or a duplicate id.
function Registry.Register(kind, profile)
  local ok, errors = Registry.Validate(kind, profile)
  if not ok then
    error("invalid " .. tostring(kind) .. " profile: " .. table.concat(errors, "; "), 2)
  end
  if registered[kind][profile.id] then
    error("duplicate " .. kind .. " profile: " .. profile.id, 2)
  end
  registered[kind][profile.id] = profile
  return profile
end

---@return table|nil
function Registry.Get(kind, id)
  local byKind = registered[kind]
  return byKind and byKind[id] or nil
end

---Like Get, but classes without their own profile fall back to the generic "_BASE" profile.
function Registry.Resolve(kind, id)
  local profile = Registry.Get(kind, id)
  if profile then
    return profile
  end
  if kind == "class" then
    return assert(Registry.Get("class", "_BASE"), "generic class profile is not registered")
  end
  error("no " .. tostring(kind) .. " profile registered for " .. tostring(id), 2)
end

---All profiles of a kind, sorted by id.
function Registry.All(kind)
  local list = {}
  for _, id in ipairs(LP.Util.SortedKeys(registered[kind] or {})) do
    list[#list + 1] = registered[kind][id]
  end
  return list
end

---Pick the spec whose talent tab has the most points. Returns nil when no points are spent or
---when two tabs tie, so the caller can fall back to a manual setting.
---@param classProfile table
---@param pointsPerTab number[] points spent per talent tab, in tab order
---@return string|nil
function Registry.DetectSpec(classProfile, pointsPerTab)
  local best, bestPoints, tie = nil, 0, false
  for index, points in ipairs(pointsPerTab or {}) do
    if points > bestPoints then
      best, bestPoints, tie = index, points, false
    elseif points == bestPoints and points > 0 then
      tie = true
    end
  end
  if not best or tie then
    return nil
  end
  return classProfile.specs[best]
end
