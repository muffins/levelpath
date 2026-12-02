local addon = require("helpers.addon")

describe("Events bus", function()
  local Events

  before_each(function()
    Events = addon.load().Events
  end)

  it("calls handlers in subscription order with the event's arguments", function()
    local bus = Events.New()
    local calls = {}
    bus:On("E", function(a, b) calls[#calls + 1] = "first " .. a .. b end)
    bus:On("E", function(a, b) calls[#calls + 1] = "second " .. a .. b end)
    assert.equal(2, bus:Emit("E", "x", "y"))
    assert.same({ "first xy", "second xy" }, calls)
  end)

  it("returns 0 for events with no handlers", function()
    assert.equal(0, Events.New():Emit("NOTHING"))
  end)

  it("unsubscribes by token", function()
    local bus = Events.New()
    local count = 0
    local token = bus:On("E", function() count = count + 1 end)
    assert.is_true(bus:Off(token))
    assert.is_false(bus:Off(token))
    bus:Emit("E")
    assert.equal(0, count)
  end)

  it("lets a handler unsubscribe itself during emit without skipping others", function()
    local bus = Events.New()
    local calls = {}
    local token
    token = bus:On("E", function() calls[#calls + 1] = 1; bus:Off(token) end)
    bus:On("E", function() calls[#calls + 1] = 2 end)
    bus:Emit("E")
    bus:Emit("E")
    assert.same({ 1, 2, 2 }, calls)
  end)

  it("isolates failing handlers when an error callback is set", function()
    local errors = {}
    local bus = Events.New(function(event, err) errors[#errors + 1] = event .. ":" .. tostring(err) end)
    local reached = false
    bus:On("E", function() error("boom", 0) end)
    bus:On("E", function() reached = true end)
    bus:Emit("E")
    assert.is_true(reached)
    assert.same({ "E:boom" }, errors)
  end)

  it("rethrows handler errors when no error callback is set", function()
    local bus = Events.New()
    bus:On("E", function() error("boom", 0) end)
    assert.has_error(function() bus:Emit("E") end, "boom")
  end)

  it("validates arguments", function()
    local bus = Events.New()
    assert.has_error(function() bus:On(1, function() end) end)
    assert.has_error(function() bus:On("E", "not a function") end)
  end)
end)
