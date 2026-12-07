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

  local function model(lines)
    return { heading = "Kobold Camp", instruction = "Kill Kobold (35, 65).", section = "At Giver (40, 60)",
             lines = lines }
  end

  it("draws heading, instruction, section and checklist, clearing old lines", function()
    view:SetPanel(model({ { text = "Accept A", state = "done" }, { text = "Accept B", state = "current" },
                          { text = "Then: C", state = "next" } }))
    assert.equal("Kobold Camp", view.heading:GetText())
    assert.equal("Kill Kobold (35, 65).", view.instruction:GetText())
    assert.equal("At Giver (40, 60)", view.section:GetText())
    assert.same({ "Accept A", "Accept B", "Then: C" }, { view.lines[1]:GetText(), view.lines[2]:GetText(), view.lines[3]:GetText() })
    view:SetPanel(model({ { text = "only one", state = "todo" } }))
    assert.equal("only one", view.lines[1]:GetText())
    assert.equal("", view.lines[2]:GetText())
    assert.is_nil(rawget(view.lines[2], "state"))
  end)

  it("strikes through done lines only, sized to the text", function()
    view:SetPanel(model({ { text = "Accept A", state = "done" }, { text = "Accept B", state = "current" } }))
    assert.is_true(view.strikes[1].shown)
    assert.equal(#"Accept A" * 6, view.strikes[1].width)
    assert.is_false(view.strikes[2].shown)
    view:SetPanel(model({ { text = "Accept B", state = "current" } }))
    assert.is_false(view.strikes[1].shown)
  end)

  it("colors lines by state: current yellow, done and later stops gray", function()
    view:SetPanel(model({ { text = "A", state = "done" }, { text = "B", state = "current" },
                          { text = "C", state = "todo" }, { text = "D", state = "next" } }))
    assert.same(LP.StepFrame.COLORS.done, view.lines[1].color)
    assert.same({ 1, 0.82, 0 }, view.lines[2].color)
    assert.same(LP.StepFrame.COLORS.todo, view.lines[3].color)
    assert.same(LP.StepFrame.COLORS.next, view.lines[4].color)
  end)

  it("minimizes to its title bar and back, keeping the arrow state", function()
    local toggles = {}
    view = LP.StepFrame.Create(api, {
      onSkip = function() end, onReplan = function() end, onMoved = function() end,
      onMinimize = function(m) toggles[#toggles + 1] = m end,
    })
    view:SetPanel(model({ { text = "Accept A", state = "done" } }))
    view:SetArrow(0.5, 10)
    view.minimize:Click()
    assert.same({ true }, toggles)
    assert.equal(LP.StepFrame.MINIMIZED_HEIGHT, view.frame.height)
    assert.is_false(view.heading.shown)
    assert.is_false(view.skip.shown)
    assert.is_false(view.strikes[1].shown)
    assert.equal("LevelPath: Kobold Camp", view.title:GetText())
    -- The arrow and distance stay on the title bar, smaller, next to the [+] button.
    assert.is_true(view.arrow.shown)
    assert.is_true(view.distance.shown)
    assert.equal(LP.StepFrame.MINI_ARROW_SIZE, view.arrow.width)
    assert.equal(view.minimize, view.arrow.point[2])
    assert.equal(view.arrow, view.distance.point[2])
    assert.is_true(view.title.width < LP.StepFrame.WIDTH - 100) -- leaves room for the arrow
    view:SetArrow(0.7, 12) -- updates while minimized show too
    assert.is_true(view.arrow.shown)
    assert.equal(0.7, view.arrow.rotation)
    assert.equal("12 yd", view.distance:GetText())
    view:SetArrow(nil)
    assert.is_false(view.arrow.shown)
    assert.is_false(view.distance.shown)
    view:SetArrow(0.5, 10)
    view.minimize:Click()
    assert.same({ true, false }, toggles)
    assert.equal(LP.StepFrame.HEIGHT, view.frame.height)
    assert.is_true(view.heading.shown)
    assert.is_true(view.arrow.shown)
    assert.equal(LP.StepFrame.ARROW_SIZE, view.arrow.width)
    assert.equal("TOPRIGHT", view.arrow.point[1])
    assert.is_true(view.strikes[1].shown)
    assert.equal("LevelPath", view.title:GetText())
  end)

  it("can start minimized", function()
    view = LP.StepFrame.Create(api, { onSkip = function() end, onReplan = function() end, onMoved = function() end },
      nil, true)
    assert.is_true(view.minimized)
    assert.equal(LP.StepFrame.MINIMIZED_HEIGHT, view.frame.height)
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
