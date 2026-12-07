-- The on-screen guide. Draws a Format/Panel.lua model:
--
--   LevelPath                                    [-]
--   Kobold Camp                          (arrow) 312 yd     <- heading: the current quest
--   Kill Kobold (Stonetalon Mountains 35, 65).               <- instruction
--   At Stonetalon Giver (40, 60)                             <- section: the current stop
--     Turn in Harpy Raiders Again    (struck through: done)
--     Accept Kobold Camp             (yellow: current)
--     Accept Kobold Candles
--     Then: Kobold Camp, Kobold Candles
--   advice line
--   status line                               [Replan] [Skip]
--
-- The [-] button collapses the frame to its title bar (showing the current quest) without hiding it;
-- the arrow and distance then move onto the title bar, so they stay in view:
--
--   LevelPath: Kobold Camp                312 yd (arrow) [+]
-- Uses the WoW frame API through `api`.
local _, LP = ...

local StepFrame = {}
LP.StepFrame = StepFrame

StepFrame.WIDTH = 380
StepFrame.HEIGHT = 250
StepFrame.MINIMIZED_HEIGHT = 28
StepFrame.LINES = LP.Panel.MAX_LINES
StepFrame.ARROW_TEXTURE = "Interface\\Minimap\\MinimapArrow"
StepFrame.ARROW_SIZE = 28
StepFrame.MINI_ARROW_SIZE = 18

-- Text colors per checklist state (r, g, b).
StepFrame.COLORS = {
  done = { 0.5, 0.5, 0.5 },
  current = { 1, 0.82, 0 },
  todo = { 0.95, 0.95, 0.95 },
  next = { 0.6, 0.6, 0.6 },
}

local TEXT_WIDTH = StepFrame.WIDTH - 70
-- Title width when minimized: room on the right for "1234 yd", the small arrow and the [+] button.
local MINI_TITLE_WIDTH = TEXT_WIDTH - 60

local function fontString(parent, font, wrap)
  local fs = parent:CreateFontString(nil, "OVERLAY", font)
  fs:SetJustifyH("LEFT")
  fs:SetWidth(TEXT_WIDTH)
  fs:SetWordWrap(wrap and true or false)
  return fs
end

local function button(api, parent, label, width, onClick)
  local b = api.CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(width, 20)
  b:SetText(label)
  b:SetScript("OnClick", function()
    onClick()
  end)
  return b
end

local function colorTexture(texture, r, g, b, a)
  if texture.SetColorTexture then
    texture:SetColorTexture(r, g, b, a)
  else
    texture:SetTexture(r, g, b, a)
  end
end

---@param handlers {onSkip: fun(), onReplan: fun(), onMoved: fun(point, relativePoint, x, y), onMinimize: fun(boolean)}
---@param saved table|nil {point, relativePoint, x, y}
---@param minimized boolean|nil start collapsed
function StepFrame.Create(api, handlers, saved, minimized)
  saved = saved or {}
  local f = api.CreateFrame("Frame", "LevelPathStepFrame", api.UIParent, "BackdropTemplate")
  f:SetSize(StepFrame.WIDTH, StepFrame.HEIGHT)
  f:SetPoint(saved.point or "TOP", api.UIParent, saved.relativePoint or "TOP", saved.x or 0, saved.y or -140)
  f:SetFrameStrata("MEDIUM")
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, relativePoint, x, y = self:GetPoint()
    handlers.onMoved(point, relativePoint, x, y)
  end)
  if f.SetBackdrop then
    f:SetBackdrop({
      bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    f:SetBackdropColor(0, 0, 0, 0.75)
  end

  local view = { frame = f, lines = {}, strikes = {}, body = {}, minimized = false, arrowVisible = false,
                 headingText = "" }

  view.title = fontString(f, "GameFontNormal", false)
  view.title:SetPoint("TOPLEFT", 10, -8)
  view.title:SetText("LevelPath")

  view.minimize = button(api, f, "-", 22, function()
    view:SetMinimized(not view.minimized)
    if handlers.onMinimize then
      handlers.onMinimize(view.minimized)
    end
  end)
  view.minimize:SetPoint("TOPRIGHT", -6, -5)

  local function body(widget)
    view.body[#view.body + 1] = widget
    return widget
  end

  view.heading = body(fontString(f, "GameFontNormalLarge", false))
  view.heading:SetPoint("TOPLEFT", view.title, "BOTTOMLEFT", 0, -8)

  view.instruction = body(fontString(f, "GameFontHighlight", true))
  view.instruction:SetPoint("TOPLEFT", view.heading, "BOTTOMLEFT", 0, -4)
  if view.instruction.SetMaxLines then
    view.instruction:SetMaxLines(2)
  end

  view.section = body(fontString(f, "GameFontDisableSmall", false))
  view.section:SetPoint("TOPLEFT", view.instruction, "BOTTOMLEFT", 0, -6)

  local anchor = view.section
  for i = 1, StepFrame.LINES do
    local line = body(fontString(f, "GameFontHighlightSmall", false))
    line:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", i == 1 and 8 or 0, -3)
    view.lines[i] = line
    -- Font strings cannot be struck through, so a one-pixel line is drawn across finished steps.
    local strike = f:CreateTexture(nil, "OVERLAY")
    colorTexture(strike, 0.75, 0.75, 0.75, 0.9)
    strike:SetHeight(1)
    strike:SetPoint("LEFT", line, "LEFT", 0, 0)
    strike:Hide()
    view.strikes[i] = strike
    anchor = line
  end

  view.advice = body(fontString(f, "GameFontNormalSmall", true))
  view.advice:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", -8, -6)

  view.status = body(fontString(f, "GameFontNormalSmall", false))
  view.status:SetPoint("BOTTOMLEFT", 10, 10)

  view.arrow = f:CreateTexture(nil, "ARTWORK")
  view.arrow:SetTexture(StepFrame.ARROW_TEXTURE)
  view.arrow:Hide()
  view.distance = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  view.distance:Hide()

  view.skip = body(button(api, f, "Skip", 64, handlers.onSkip))
  view.skip:SetPoint("BOTTOMRIGHT", -8, 6)
  view.replan = body(button(api, f, "Replan", 64, handlers.onReplan))
  view.replan:SetPoint("RIGHT", view.skip, "LEFT", -4, 0)

  ---Draw a Format/Panel.lua model.
  function view:SetPanel(model)
    self.headingText = model.heading or ""
    self.heading:SetText(self.headingText)
    self.instruction:SetText(model.instruction or "")
    self.section:SetText(model.section or "")
    local lines = model.lines or {}
    for i = 1, StepFrame.LINES do
      local line, strike, item = self.lines[i], self.strikes[i], lines[i]
      line:SetText(item and item.text or "")
      local color = StepFrame.COLORS[item and item.state or "todo"] or StepFrame.COLORS.todo
      line:SetTextColor(color[1], color[2], color[3])
      local struck = item ~= nil and item.state == "done" and not self.minimized
      if struck then
        local width = line.GetStringWidth and line:GetStringWidth() or nil
        strike:SetWidth(math.min(width or TEXT_WIDTH, TEXT_WIDTH))
        strike:Show()
      else
        strike:Hide()
      end
      line.state = item and item.state or nil
    end
    self:UpdateTitle()
  end

  ---Plain message in place of a route ("Planning your route...", missing data pack).
  function view:SetMessage(heading, instruction)
    self:SetPanel({ heading = heading, instruction = instruction, lines = {} })
  end

  function view:SetStatus(text)
    self.status:SetText(text or "")
  end

  function view:SetAdvice(text)
    self.advice:SetText(text or "")
  end

  ---Place the arrow and distance: large under the [-] button, or small on the title bar when minimized.
  function view:LayoutArrow()
    self.arrow:ClearAllPoints()
    self.distance:ClearAllPoints()
    if self.minimized then
      self.arrow:SetSize(StepFrame.MINI_ARROW_SIZE, StepFrame.MINI_ARROW_SIZE)
      self.arrow:SetPoint("RIGHT", self.minimize, "LEFT", -6, 0)
      self.distance:SetPoint("RIGHT", self.arrow, "LEFT", -4, 0)
      self.title:SetWidth(MINI_TITLE_WIDTH)
    else
      self.arrow:SetSize(StepFrame.ARROW_SIZE, StepFrame.ARROW_SIZE)
      self.arrow:SetPoint("TOPRIGHT", -16, -30)
      self.distance:SetPoint("TOP", self.arrow, "BOTTOM", 0, -2)
      self.title:SetWidth(TEXT_WIDTH)
    end
  end

  ---Rotate the arrow by `turn` radians (counter-clockwise positive) and show the distance, or hide
  ---both when nil. Shown whether or not the frame is minimized.
  function view:SetArrow(turn, yards)
    if turn == nil then
      self.arrowVisible = false
      self.arrow:Hide()
      self.distance:SetText("")
      self.distance:Hide()
      return
    end
    self.arrowVisible = true
    self.arrow:SetRotation(turn)
    self.distance:SetText(math.floor(yards + 0.5) .. " yd")
    self.arrow:Show()
    self.distance:Show()
  end

  function view:UpdateTitle()
    if self.minimized and self.headingText ~= "" then
      self.title:SetText("LevelPath: " .. self.headingText)
    else
      self.title:SetText("LevelPath")
    end
  end

  ---Collapse to the title bar (still visible and draggable) or expand again.
  function view:SetMinimized(collapse)
    self.minimized = collapse and true or false
    for _, widget in ipairs(self.body) do
      if self.minimized then widget:Hide() else widget:Show() end
    end
    for i, strike in ipairs(self.strikes) do
      if self.minimized or self.lines[i].state ~= "done" then strike:Hide() else strike:Show() end
    end
    self:LayoutArrow()
    if self.arrowVisible then
      self.arrow:Show()
      self.distance:Show()
    else
      self.arrow:Hide()
      self.distance:Hide()
    end
    self.frame:SetHeight(self.minimized and StepFrame.MINIMIZED_HEIGHT or StepFrame.HEIGHT)
    self.minimize:SetText(self.minimized and "+" or "-")
    self:UpdateTitle()
  end

  function view:Show() self.frame:Show() end
  function view:Hide() self.frame:Hide() end
  function view:IsShown() return self.frame:IsShown() end

  view:LayoutArrow()
  if minimized then
    view:SetMinimized(true)
  end
  return view
end
