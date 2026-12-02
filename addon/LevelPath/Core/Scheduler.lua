-- Cooperative scheduler: spreads long work (planning) over many frames so the game never
-- stutters, and debounces bursts of events into one call. The clock is injected (milliseconds),
-- so this is pure Lua and fully testable; in game the bootstrap passes debugprofilestop.
local _, LP = ...

local Scheduler = {}
LP.Scheduler = Scheduler

local S = {}
S.__index = S

---@param opts {clock: fun(): number, budgetMs: number|nil, onError: fun(name: string, err: any)|nil}
function Scheduler.New(opts)
  assert(opts and type(opts.clock) == "function", "Scheduler.New needs a clock function")
  return setmetatable({
    clock = opts.clock,
    budgetMs = opts.budgetMs or 4,
    onError = opts.onError,
    tasks = {}, -- ordered list of {name, co, onDone}
    timers = {}, -- name -> {due, fn}
    sliceStart = nil,
  }, S)
end

---Start a background task. `fn(checkpoint)` should call checkpoint() regularly; it yields once
---the frame budget is used up. Starting a task with a name that is already running replaces it.
---@param name string
---@param fn fun(checkpoint: fun())
---@param onDone fun(result: any)|nil
function S:Run(name, fn, onDone)
  self:Cancel(name)
  local scheduler = self
  local function checkpoint()
    if scheduler.sliceStart and scheduler.clock() - scheduler.sliceStart >= scheduler.budgetMs then
      coroutine.yield()
    end
  end
  local co = coroutine.create(function()
    return fn(checkpoint)
  end)
  self.tasks[#self.tasks + 1] = { name = name, co = co, onDone = onDone }
end

---@return boolean true if a task or timer with this name was cancelled
function S:Cancel(name)
  local cancelled = false
  for i = #self.tasks, 1, -1 do
    if self.tasks[i].name == name then
      table.remove(self.tasks, i)
      cancelled = true
    end
  end
  if self.timers[name] then
    self.timers[name] = nil
    cancelled = true
  end
  return cancelled
end

---Call fn once, `delayMs` after the last Debounce call with this name.
function S:Debounce(name, delayMs, fn)
  self.timers[name] = { due = self.clock() + delayMs, fn = fn }
end

function S:IsRunning(name)
  for _, task in ipairs(self.tasks) do
    if task.name == name then
      return true
    end
  end
  return false
end

function S:Pending()
  return #self.tasks
end

---Advance work: fire due timers, then resume tasks until this frame's budget is spent.
---Called every frame (OnUpdate) in game.
function S:Tick()
  local now = self.clock()

  local due = {}
  for name, timer in pairs(self.timers) do
    if now >= timer.due then
      due[#due + 1] = name
    end
  end
  table.sort(due)
  for _, name in ipairs(due) do
    local timer = self.timers[name]
    self.timers[name] = nil
    self:_call(name, timer.fn)
  end

  self.sliceStart = self.clock()
  while #self.tasks > 0 and self.clock() - self.sliceStart < self.budgetMs do
    local task = self.tasks[1]
    local ok, result = coroutine.resume(task.co)
    if not ok then
      table.remove(self.tasks, 1)
      self:_report(task.name, result)
    elseif coroutine.status(task.co) == "dead" then
      table.remove(self.tasks, 1)
      if task.onDone then
        self:_call(task.name, task.onDone, result)
      end
    end
    -- A task that yielded used up the budget, so the loop condition ends this frame's slice.
  end
  self.sliceStart = nil
end

function S:_call(name, fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok then
    self:_report(name, err)
  end
end

function S:_report(name, err)
  if self.onError then
    self.onError(name, err)
  else
    error(err, 0)
  end
end
