-- A fake WoW API built from a declarative character description. Supports both API styles the
-- context reader handles: "modern" (C_QuestLog.GetInfo etc.) and "classic" (GetQuestLogTitle etc.).
local M = {}

---Default character: the design doc's level 26 Tauren Protection warrior on Forever.
function M.defaultCharacter()
  return {
    style = "modern", -- or "classic"
    talentStyle = "classic", -- GetTalentTabInfo layout: "classic" or "modern"
    projectIsForever = true,
    interface = 16001,
    level = 26, xp = 8120, xpMax = 19800, rested = 4000, maxLevel = 60,
    race = { name = "Tauren", file = "Tauren", id = 6 },
    class = { name = "Warrior", token = "WARRIOR", id = 1 },
    faction = "Horde",
    map = { id = 1413, x = 0.512, y = 0.304 },
    talents = { { name = "Arms", points = 5 }, { name = "Fury", points = 0 }, { name = "Protection", points = 16 } },
    quests = {
      { id = 881, title = "Echeyakee", complete = false,
        objectives = { { text = "Echeyakee slain: 0/1", done = 0, need = 1, finished = false } } },
      { id = 867, title = "Harpy Raiders", complete = true,
        objectives = { { text = "Witchwing Talon: 8/8", done = 8, need = 8, finished = true } } },
    },
    completed = { 840, 844 },
    now = 1764633600,
  }
end

local function copy(t)
  if type(t) ~= "table" then
    return t
  end
  local c = {}
  for k, v in pairs(t) do
    c[k] = copy(v)
  end
  return c
end

---Build an api table. Mutate `api._char` between calls to simulate changes.
function M.new(overrides)
  local char = M.defaultCharacter()
  for k, v in pairs(overrides or {}) do
    char[k] = v
  end

  local api = { _char = char, printed = {}, frames = {}, clockMs = 0 }

  function api.print(msg) api.printed[#api.printed + 1] = msg end
  function api.debugprofilestop() return api.clockMs end
  function api.time() return char.now end

  api.WOW_PROJECT_CAMELOT = 18
  api.WOW_PROJECT_ID = char.projectIsForever and 18 or 2
  function api.GetBuildInfo() return "1.16.1", "12345", "Dec 1 2026", char.interface end

  function api.UnitLevel() return char.level end
  function api.UnitXP() return char.xp end
  function api.UnitXPMax() return char.xpMax end
  function api.GetXPExhaustion() return char.rested end
  function api.GetMaxPlayerLevel() return char.maxLevel end
  function api.UnitRace() return char.race.name, char.race.file, char.race.id end
  function api.UnitClass() return char.class.name, char.class.token, char.class.id end
  function api.UnitFactionGroup() return char.faction, char.faction end

  api.C_Map = {
    GetBestMapForUnit = function() return char.map and char.map.id end,
    GetPlayerMapPosition = function()
      if not (char.map and char.map.x) then return nil end
      return { GetXY = function() return char.map.x, char.map.y end }
    end,
  }

  function api.GetNumTalentTabs() return #char.talents end
  function api.GetTalentTabInfo(i)
    local tab = char.talents[i]
    if char.talentStyle == "modern" then
      return 100 + i, tab.name, "description", "icon", tab.points
    end
    return tab.name, "icon", tab.points, "WarriorTab" .. i
  end

  if char.style == "modern" then
    api.C_QuestLog = {
      GetNumQuestLogEntries = function() return #char.quests + 1, #char.quests end,
      GetInfo = function(index)
        if index == 1 then
          return { title = "The Barrens", isHeader = true, questID = 0 }
        end
        local q = char.quests[index - 1]
        return q and { title = q.title, isHeader = false, questID = q.id, isComplete = q.complete } or nil
      end,
      GetQuestObjectives = function(questId)
        for _, q in ipairs(char.quests) do
          if q.id == questId then
            local list = {}
            for i, o in ipairs(q.objectives) do
              list[i] = { text = o.text, numFulfilled = o.done, numRequired = o.need, finished = o.finished }
            end
            return list
          end
        end
        return {}
      end,
      IsComplete = function(questId)
        for _, q in ipairs(char.quests) do
          if q.id == questId then return q.complete end
        end
        return false
      end,
      GetAllCompletedQuestIDs = function() return copy(char.completed) end,
      GetMaxNumQuestsCanAccept = char.questLogMax and function() return char.questLogMax end or nil,
    }
  else
    -- Classic globals: entry 1 is a header, quests follow.
    function api.GetNumQuestLogEntries() return #char.quests + 1, #char.quests end
    function api.GetQuestLogTitle(index)
      if index == 1 then
        return "The Barrens", 0, nil, true, false, nil, 0, 0
      end
      local q = char.quests[index - 1]
      return q.title, 20, nil, false, false, q.complete and 1 or nil, 0, q.id
    end
    function api.GetNumQuestLeaderBoards(index)
      local q = char.quests[index - 1]
      return q and #q.objectives or 0
    end
    function api.GetQuestLogLeaderBoard(i, index)
      local o = char.quests[index - 1].objectives[i]
      return o.text, "monster", o.finished
    end
    function api.GetQuestsCompleted()
      local set = {}
      for _, id in ipairs(char.completed) do set[id] = true end
      return set
    end
  end

  -- Widgets record what the code does to them; methods the tests do not care about are no-ops.
  local noop = function() end
  local function widget(kind, name)
    local w = { kind = kind, name = name, events = {}, scripts = {}, shown = true, children = {} }
    function w:RegisterEvent(event) self.events[event] = true end
    function w:SetScript(script, fn) self.scripts[script] = fn end
    function w:GetScript(script) return self.scripts[script] end
    function w:Show() self.shown = true end
    function w:Hide() self.shown = false end
    function w:IsShown() return self.shown end
    function w:SetText(text) self.text = text end
    function w:GetText() return self.text end
    function w:SetTextColor(r, g, b) self.color = { r, g, b } end
    function w:GetStringWidth() return #(self.text or "") * 6 end
    function w:SetHeight(h) self.height = h end
    function w:SetWidth(width) self.width = width end
    function w:SetSize(width, h) self.width, self.height = width, h end
    function w:SetRotation(r) self.rotation = r end
    function w:SetPoint(...) self.point = { ... } end
    function w:GetPoint() return unpack(self.point or {}) end
    function w:CreateFontString(childName)
      local fs = widget("FontString", childName)
      self.children[#self.children + 1] = fs
      return fs
    end
    function w:CreateTexture(childName)
      local tx = widget("Texture", childName)
      self.children[#self.children + 1] = tx
      return tx
    end
    function w:Click() if self.scripts.OnClick then self.scripts.OnClick(self, "LeftButton") end end
    return setmetatable(w, { __index = function() return noop end })
  end
  api.UIParent = widget("Frame", "UIParent")

  function api.CreateFrame(kind, name, parent)
    local frame = widget(kind, name)
    frame.parent = parent
    if parent and parent.children then
      parent.children[#parent.children + 1] = frame
    end
    api.frames[#api.frames + 1] = frame
    return frame
  end

  function api.GetPlayerFacing() return char.facing or 0 end

  ---Fire a game event through every frame registered for it.
  function api.fire(event, ...)
    for _, frame in ipairs(api.frames) do
      if frame.events[event] and frame.scripts.OnEvent then
        frame.scripts.OnEvent(frame, event, ...)
      end
    end
  end

  ---Advance the clock and run one frame of OnUpdate.
  function api.advance(ms)
    api.clockMs = api.clockMs + (ms or 16)
    for _, frame in ipairs(api.frames) do
      if frame.scripts.OnUpdate then
        frame.scripts.OnUpdate(frame, (ms or 16) / 1000)
      end
    end
  end

  function api.slash(input)
    return api.SlashCmdList.LEVELPATH(input)
  end

  return api
end

return M
