local addon = require("helpers.addon")

describe("Scheduler", function()
  local Scheduler, now

  local function clock() return now end

  before_each(function()
    Scheduler = addon.load().Scheduler
    now = 0
  end)

  it("requires a clock", function()
    assert.has_error(function() Scheduler.New({}) end)
  end)

  it("runs a short task to completion in one tick and calls onDone with its result", function()
    local s = Scheduler.New({ clock = clock, budgetMs = 4 })
    local result
    s:Run("t", function() return 42 end, function(r) result = r end)
    s:Tick()
    assert.equal(42, result)
    assert.equal(0, s:Pending())
  end)

  it("spreads long work across ticks, never exceeding the budget by more than one step", function()
    local s = Scheduler.New({ clock = clock, budgetMs = 4 })
    local steps, done = 0, false
    s:Run("long", function(checkpoint)
      for _ = 1, 20 do
        now = now + 1 -- each step costs 1 ms
        steps = steps + 1
        checkpoint()
      end
    end, function() done = true end)

    local ticks = 0
    while not done and ticks < 100 do
      local before = steps
      s:Tick()
      ticks = ticks + 1
      assert.is_true(steps - before <= 4, "a tick did more work than its budget")
    end
    assert.is_true(done)
    assert.equal(20, steps)
    assert.is_true(ticks >= 5)
  end)

  it("replaces a running task started again under the same name", function()
    local s = Scheduler.New({ clock = clock })
    local seen = {}
    s:Run("plan", function() seen[#seen + 1] = "old" end)
    s:Run("plan", function() seen[#seen + 1] = "new" end)
    s:Tick()
    assert.same({ "new" }, seen)
  end)

  it("cancels tasks and timers by name", function()
    local s = Scheduler.New({ clock = clock })
    local ran = false
    s:Run("t", function() ran = true end)
    s:Debounce("d", 10, function() ran = true end)
    assert.is_true(s:Cancel("t"))
    assert.is_true(s:Cancel("d"))
    assert.is_false(s:Cancel("missing"))
    now = 100
    s:Tick()
    assert.is_false(ran)
  end)

  it("debounces a burst of calls into one call after the quiet period", function()
    local s = Scheduler.New({ clock = clock })
    local calls = 0
    for i = 0, 4 do
      now = i * 100
      s:Debounce("refresh", 750, function() calls = calls + 1 end)
      s:Tick()
    end
    now = 400 + 749
    s:Tick()
    assert.equal(0, calls)
    now = 400 + 750
    s:Tick()
    assert.equal(1, calls)
    now = 5000
    s:Tick()
    assert.equal(1, calls)
  end)

  it("reports task errors to onError and keeps running other tasks", function()
    local errors = {}
    local s = Scheduler.New({ clock = clock, onError = function(name, err) errors[#errors + 1] = name .. ":" .. err end })
    local ok = false
    s:Run("bad", function() error("boom", 0) end)
    s:Run("good", function() ok = true end)
    s:Tick()
    assert.same({ "bad:boom" }, errors)
    assert.is_true(ok)
  end)

  it("rethrows errors when no onError is set", function()
    local s = Scheduler.New({ clock = clock })
    s:Run("bad", function() error("boom", 0) end)
    assert.has_error(function() s:Tick() end, "boom")
  end)

  it("IsRunning reflects queued tasks", function()
    local s = Scheduler.New({ clock = clock })
    s:Run("t", function() end)
    assert.is_true(s:IsRunning("t"))
    s:Tick()
    assert.is_false(s:IsRunning("t"))
  end)
end)
