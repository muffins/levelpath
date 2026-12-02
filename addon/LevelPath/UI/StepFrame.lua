-- The on-screen guide: current step, the next few greyed out, a status line, zone advice, a small
-- arrow with distance, and Skip / Replan buttons. Uses the WoW frame API through `api`.
local _, LP = ...

local StepFrame = {}
LP.StepFrame = StepFrame

StepFrame.WIDTH = 380
StepFrame.UPCOMING = 3
StepFrame.ARROW_TEXTURE = "Interface\\Minimap\\MinimapArrow"

local function fontString(parent, font)
  local fs = parent:CreateFontString(nil, "OVERLAY", font)
  fs:SetJustifyH("LEFT")
  fs:SetWidth(StepFrame.WIDTH - 60)
  fs:SetWordWrap(true)
  return fs
end

local function button(api, parent, label, onClick)
  local b = api.CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(64, 20)
  b:SetText(label)
  b:SetScript("OnClick", function()
    onClick()
  end)
  return b
end

---@param handlers {onSkip: fun(), onReplan: fun(), onMoved: fun(point, relativePoint, x, y)}
---@param saved table|nil {point, relativePoint, x, y}
function StepFrame.Create(api, handlers, saved)
  saved = saved or {}
  local f = api.CreateFrame("Frame", "LevelPathStepFrame", api.UIParent, "BackdropTemplate")
  f:SetSize(StepFrame.WIDTH, 150)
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

  local view = { frame = f, upcoming = {} }

  view.title = fontString(f, "GameFontNormal")
  view.title:SetPoint("TOPLEFT", 10, -8)
  view.title:SetText("LevelPath")

  view.current = fontString(f, "GameFontHighlight")
  view.current:SetPoint("TOPLEFT", view.title, "BOTTOMLEFT", 0, -6)

  local anchor = view.current
  for i = 1, StepFrame.UPCOMING do
    local line = fontString(f, "GameFontDisableSmall")
    line:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -3)
    view.upcoming[i] = line
    anchor = line
  end

  view.advice = fontString(f, "GameFontNormalSmall")
  view.advice:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -6)

  view.status = fontString(f, "GameFontNormalSmall")
  view.status:SetPoint("BOTTOMLEFT", 10, 8)

  view.arrow = f:CreateTexture(nil, "ARTWORK")
  view.arrow:SetTexture(StepFrame.ARROW_TEXTURE)
  view.arrow:SetSize(28, 28)
  view.arrow:SetPoint("TOPRIGHT", -12, -10)
  view.distance = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  view.distance:SetPoint("TOP", view.arrow, "BOTTOM", 0, -2)

  view.skip = button(api, f, "Skip", handlers.onSkip)
  view.skip:SetPoint("BOTTOMRIGHT", -8, 6)
  view.replan = button(api, f, "Replan", handlers.onReplan)
  view.replan:SetPoint("RIGHT", view.skip, "LEFT", -4, 0)

  ---@param current string|nil
  ---@param upcoming string[]
  function view:SetSteps(current, upcoming)
    self.current:SetText(current or "")
    for i = 1, StepFrame.UPCOMING do
      self.upcoming[i]:SetText(upcoming[i] or "")
    end
  end

  function view:SetStatus(text)
    self.status:SetText(text or "")
  end

  function view:SetAdvice(text)
    self.advice:SetText(text or "")
  end

  ---Rotate the arrow by `turn` radians (counter-clockwise positive), or hide it when nil.
  function view:SetArrow(turn, yards)
    if turn == nil then
      self.arrow:Hide()
      self.distance:SetText("")
      return
    end
    self.arrow:Show()
    self.arrow:SetRotation(turn)
    self.distance:SetText(math.floor(yards + 0.5) .. " yd")
  end

  function view:Show() self.frame:Show() end
  function view:Hide() self.frame:Hide() end
  function view:IsShown() return self.frame:IsShown() end

  return view
end
