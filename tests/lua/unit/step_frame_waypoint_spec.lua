local addon = require("helpers.addon")
local wow = require("mocks.wow_api")
local F = require("fixtures.barrens_world")

describe("StepFrame", function()
  local LP, api, view, calls

  before_each(function()
    LP = addon.load()
    api = wow.new()
    calls = {}
    view = LP.StepFrame.Create(api, {
      onSkip = function() calls[#calls + 1] = "skip" end,
      onReplan = function() calls[#calls + 1] = "replan" end,
      onMoved = function(point, rel, x, y) calls[#calls + 1] = table.concat({ point, rel, x, y }, ",") end,
    }, { point = "CENTER", relativePoint = "CENTER", x = 10, y = 20 })
  end)

  it("restores its saved position", function()
    local point, parent, rel, x, y = view.frame:GetPoint()
    assert.same({ "CENTER", api.UIParent, "CENTER", 10, 20 }, { point, parent, rel, x, y })
  end)

  it("shows the current step and up to three upcoming ones, clearing old lines", function()
    view:SetSteps("Accept A", { "B", "C", "D" })
    assert.equal("Accept A", view.current:GetText())
    assert.same({ "B", "C", "D" }, { view.upcoming[1]:GetText(), view.upcoming[2]:GetText(), view.upcoming[3]:GetText() })
    view:SetSteps("Next", { "only one" })
    assert.same({ "only one", "", "" }, { view.upcoming[1]:GetText(), view.upcoming[2]:GetText(), view.upcoming[3]:GetText() })
  end)

  it("rotates the arrow and shows distance, or hides it", function()
    view:SetArrow(1.25, 87.6)
    assert.equal(1.25, view.arrow.rotation)
    assert.is_true(view.arrow.shown)
    assert.equal("88 yd", view.distance:GetText())
    view:SetArrow(nil)
    assert.is_false(view.arrow.shown)
    assert.equal("", view.distance:GetText())
  end)

  it("wires the buttons and reports where it was dragged", function()
    view.skip:Click()
    view.replan:Click()
    view.frame.point = { "TOPLEFT", api.UIParent, "TOPLEFT", 100, -50 }
    view.frame.scripts.OnDragStop(view.frame)
    assert.same({ "skip", "replan", "TOPLEFT,TOPLEFT,100,-50" }, calls)
  end)

  it("shows status and advice text, and can be hidden", function()
    view:SetStatus("Level 26")
    view:SetAdvice(nil)
    assert.equal("Level 26", view.status:GetText())
    assert.equal("", view.advice:GetText())
    view:Hide()
    assert.is_false(view:IsShown())
  end)
end)

describe("Waypoint", function()
  local LP, world

  local function tomtom()
    local tt = { added = {}, removed = {} }
    function tt:AddWaypoint(m, x, y, opts)
      self.added[#self.added + 1] = { m, x, y, opts.title }
      return "uid" .. #self.added
    end
    function tt:RemoveWaypoint(uid) self.removed[#self.removed + 1] = uid end
    return tt
  end

  before_each(function()
    LP = addon.load()
    world = F.world(LP)
  end)

  it("adds a TomTom waypoint on the zone's map, replacing the previous one", function()
    local api = { TomTom = tomtom() }
    local wp = LP.Waypoint.New(api)
    assert.is_true(wp:Set(world, { zone = 406, x = 40, y = 60 }, "Accept Kobold Camp"))
    assert.same({ 1442, 0.4, 0.6, "Accept Kobold Camp" }, api.TomTom.added[1])
    assert.is_true(wp:Set(world, { zone = 406, x = 40, y = 60 }, "Accept Kobold Camp"))
    assert.equal(1, #api.TomTom.added) -- unchanged point: not re-added
    wp:Set(world, { zone = 17, x = 52, y = 31 }, "Turn in")
    assert.same({ "uid1" }, api.TomTom.removed)
    assert.equal(2, #api.TomTom.added)
    wp:Clear()
    assert.same({ "uid1", "uid2" }, api.TomTom.removed)
  end)

  it("reports false without TomTom or a known map", function()
    assert.is_false(LP.Waypoint.New({}):Set(world, { zone = 406, x = 1, y = 1 }, "x"))
    assert.is_false(LP.Waypoint.New({ TomTom = tomtom() }):Set(world, { zone = 999, x = 1, y = 1 }, "x"))
    assert.is_false(LP.Waypoint.New({ TomTom = tomtom() }):Set(world, nil, "x"))
  end)
end)
