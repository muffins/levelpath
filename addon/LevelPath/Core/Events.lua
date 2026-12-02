-- A tiny event bus. Game events are forwarded into it by Adapters/WowEvents.lua, and internal
-- events (for example "LP_CONTEXT_UPDATED") use the same bus. Pure Lua: no WoW API.
local _, LP = ...

local Events = {}
LP.Events = Events

local Bus = {}
Bus.__index = Bus

---@param onError fun(event: string, err: any)|nil called when a handler raises; defaults to rethrowing
function Events.New(onError)
  return setmetatable({
    handlers = {}, -- event -> list of {id, fn}
    nextId = 0,
    onError = onError,
  }, Bus)
end

---Subscribe to an event.
---@return integer token for Off()
function Bus:On(event, fn)
  assert(type(event) == "string", "event must be a string")
  assert(type(fn) == "function", "handler must be a function")
  self.nextId = self.nextId + 1
  local list = self.handlers[event]
  if not list then
    list = {}
    self.handlers[event] = list
  end
  list[#list + 1] = { id = self.nextId, fn = fn }
  return self.nextId
end

---Unsubscribe by token. Returns true if a handler was removed.
function Bus:Off(token)
  for _, list in pairs(self.handlers) do
    for i, entry in ipairs(list) do
      if entry.id == token then
        table.remove(list, i)
        return true
      end
    end
  end
  return false
end

---Call every handler for `event` in subscription order. A failing handler does not stop the
---others when an onError callback is set.
function Bus:Emit(event, ...)
  local list = self.handlers[event]
  if not list then
    return 0
  end
  -- Copy so handlers may subscribe or unsubscribe while we iterate.
  local snapshot = {}
  for i, entry in ipairs(list) do
    snapshot[i] = entry
  end
  for _, entry in ipairs(snapshot) do
    if self.onError then
      local ok, err = pcall(entry.fn, ...)
      if not ok then
        self.onError(event, err)
      end
    else
      entry.fn(...)
    end
  end
  return #snapshot
end

---Number of handlers for an event (for tests and diagnostics).
function Bus:Count(event)
  local list = self.handlers[event]
  return list and #list or 0
end
