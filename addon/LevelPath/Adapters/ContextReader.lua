-- Reads the live character into a PlayerContext. Every WoW call goes through `api` (_G in game, a
-- mock in tests). Like Questie's compatibility layer, it prefers the modern C_QuestLog API and falls
-- back to the Classic globals, because the Forever client is built on the modern engine and Questie
-- notes that Retail availability does not prove Forever support.
local _, LP = ...

local Reader = {}
LP.ContextReader = Reader

-- Forever's WOW_PROJECT_ID is WOW_PROJECT_CAMELOT (Questie Modules/VersionCheck.lua); interface 16xxx
-- is a fallback in case the constant is missing.
function Reader.DetectVersion(api)
  if api.WOW_PROJECT_ID ~= nil and api.WOW_PROJECT_CAMELOT ~= nil and api.WOW_PROJECT_ID == api.WOW_PROJECT_CAMELOT then
    return "forever"
  end
  if api.GetBuildInfo then
    local interface = select(4, api.GetBuildInfo())
    if type(interface) == "number" and interface >= 16000 and interface < 17000 then
      return "forever"
    end
  end
  return "classic"
end

local function parseCounts(text)
  if type(text) ~= "string" then
    return nil, nil
  end
  local done, need = text:match("(%d+)%s*/%s*(%d+)%s*$")
  return tonumber(done), tonumber(need)
end

local function readModernQuestLog(api)
  local QL = api.C_QuestLog
  local log = {}
  local count = QL.GetNumQuestLogEntries()
  for index = 1, count do
    local info = QL.GetInfo(index)
    if info and not info.isHeader and info.questID and info.questID > 0 then
      local objectives = {}
      local raw = QL.GetQuestObjectives and QL.GetQuestObjectives(info.questID) or {}
      for i, objective in ipairs(raw) do
        objectives[i] = {
          done = objective.numFulfilled or 0,
          need = objective.numRequired or 0,
          finished = objective.finished and true or false,
        }
      end
      local complete
      if QL.IsComplete then
        complete = QL.IsComplete(info.questID) and true or false
      else
        complete = info.isComplete and true or false
      end
      log[info.questID] = { complete = complete, objectives = objectives }
    end
  end
  return log
end

local function readClassicQuestLog(api)
  local log = {}
  local count = api.GetNumQuestLogEntries()
  for index = 1, count do
    -- title, level, suggestedGroup, isHeader, isCollapsed, isComplete, frequency, questID
    local _, _, _, isHeader, _, isComplete, _, questId = api.GetQuestLogTitle(index)
    if not isHeader and questId and questId > 0 then
      local objectives = {}
      local boards = api.GetNumQuestLeaderBoards and api.GetNumQuestLeaderBoards(index) or 0
      for i = 1, boards do
        local text, _, finished = api.GetQuestLogLeaderBoard(i, index)
        local done, need = parseCounts(text)
        objectives[i] = { done = done or 0, need = need or 0, finished = finished and true or false }
      end
      -- isComplete is 1 when done, -1 when failed, nil otherwise.
      log[questId] = { complete = isComplete == 1 or isComplete == true, objectives = objectives }
    end
  end
  return log
end

---@return table questLog [questId] = {complete, objectives}
function Reader.ReadQuestLog(api)
  if api.C_QuestLog and api.C_QuestLog.GetInfo and api.C_QuestLog.GetNumQuestLogEntries then
    return readModernQuestLog(api)
  elseif api.GetNumQuestLogEntries and api.GetQuestLogTitle then
    return readClassicQuestLog(api)
  end
  return {}
end

---How many quests the log can hold, from the client when it says (modern API), else nil.
---@return number|nil
function Reader.ReadQuestLogMax(api)
  local QL = api.C_QuestLog
  if QL and QL.GetMaxNumQuestsCanAccept then
    local n = QL.GetMaxNumQuestsCanAccept()
    if type(n) == "number" and n > 0 then
      return n
    end
  end
  return nil
end

---@return table completed [questId] = true
---@return boolean known false when the client offers no completed-quest list
function Reader.ReadCompleted(api)
  local completed = {}
  if api.C_QuestLog and api.C_QuestLog.GetAllCompletedQuestIDs then
    for _, id in ipairs(api.C_QuestLog.GetAllCompletedQuestIDs() or {}) do
      completed[id] = true
    end
    return completed, true
  elseif api.GetQuestsCompleted then
    for id, done in pairs(api.GetQuestsCompleted() or {}) do
      if done then
        completed[id] = true
      end
    end
    return completed, true
  end
  return completed, false
end

---@return number|nil mapId, number|nil x, number|nil y  (x, y in map percent 0..100)
function Reader.ReadPosition(api)
  local Map = api.C_Map
  if not (Map and Map.GetBestMapForUnit) then
    return nil, nil, nil
  end
  local mapId = Map.GetBestMapForUnit("player")
  if not mapId then
    return nil, nil, nil
  end
  local pos = Map.GetPlayerMapPosition and Map.GetPlayerMapPosition(mapId, "player")
  if not pos then
    return mapId, nil, nil -- the client hides your position inside instances
  end
  local x, y = pos:GetXY()
  return mapId, x * 100, y * 100
end

---Points spent per talent tab, handling both GetTalentTabInfo return layouts:
---Classic (name, icon, pointsSpent, ...) and newer (id, name, description, icon, pointsSpent, ...).
---@return number[]|nil
function Reader.ReadTalentPoints(api)
  if not (api.GetNumTalentTabs and api.GetTalentTabInfo) then
    return nil
  end
  local points = {}
  for tab = 1, api.GetNumTalentTabs() do
    local a, b, c, _, e = api.GetTalentTabInfo(tab)
    if type(a) == "number" and type(b) == "string" then
      points[tab] = tonumber(e) or 0
    else
      points[tab] = tonumber(c) or 0
    end
  end
  return points
end

---Build the PlayerContext.
---@param api table
---@param settings table|nil per-character settings (specOverride)
function Reader.Read(api, settings)
  settings = settings or {}
  local _, _, raceId = api.UnitRace("player")
  local _, classToken, classId = api.UnitClass("player")
  local questLog = Reader.ReadQuestLog(api)
  local completed, completedKnown = Reader.ReadCompleted(api)
  local mapId, x, y = Reader.ReadPosition(api)

  local spec = settings.specOverride
  if not spec then
    local classProfile = LP.Profiles.Resolve("class", classToken)
    spec = LP.Profiles.DetectSpec(classProfile, Reader.ReadTalentPoints(api))
  end

  return LP.Context.New({
    version = Reader.DetectVersion(api),
    faction = api.UnitFactionGroup("player"),
    raceId = raceId,
    classToken = classToken,
    classId = classId,
    spec = spec,
    level = api.UnitLevel("player"),
    xp = api.UnitXP("player"),
    xpMax = api.UnitXPMax("player"),
    rested = api.GetXPExhaustion and api.GetXPExhaustion() or 0,
    maxLevel = api.GetMaxPlayerLevel and api.GetMaxPlayerLevel() or nil,
    mapId = mapId,
    x = x,
    y = y,
    questLog = questLog,
    completed = completed,
    completedKnown = completedKnown,
    questLogMax = Reader.ReadQuestLogMax(api),
    capturedAt = api.time and api.time() or nil,
  })
end
