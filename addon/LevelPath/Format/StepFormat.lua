-- Text for route steps. Pure formatting: no WoW API, so it is unit-tested.
local _, LP = ...

local StepFormat = {}
LP.StepFormat = StepFormat

local K = LP.Route.KINDS
local floor = math.floor

local function questName(world, id)
  local q = world.quests[id]
  return q and q.name or ("quest " .. tostring(id))
end

local function entityName(world, kind, id)
  local t = kind == "object" and world.objects or world.npcs
  local e = id and t[id]
  return e and e.name or nil
end

---"(52, 31)" in the current zone, "(Stonetalon Mountains 40, 60)" elsewhere, "" when unknown.
function StepFormat.Where(world, point, currentZone)
  if not point then
    return ""
  end
  local coords = floor(point.x + 0.5) .. ", " .. floor(point.y + 0.5)
  if point.zone ~= currentZone then
    return " (" .. LP.World.ZoneName(world, point.zone) .. " " .. coords .. ")"
  end
  return " (" .. coords .. ")"
end

local function objectiveText(ctx, world, quest)
  local parts = {}
  if LP.QuestEstimate.IsEventQuest(world, quest) then
    local at = entityName(world, "npc", quest.killNpcs and quest.killNpcs[1])
    parts[#parts + 1] = "complete the event" .. (at and (" at " .. at) or "")
  else
    for _, id in ipairs(quest.killNpcs or {}) do
      parts[#parts + 1] = "kill " .. (entityName(world, "npc", id) or "targets")
    end
  end
  for _, id in ipairs(quest.collectItems or {}) do
    local item = world.items[id]
    local source = entityName(world, "npc", quest.itemNpcs and quest.itemNpcs[1])
      or entityName(world, "object", quest.itemObjects and quest.itemObjects[1])
    parts[#parts + 1] = "collect " .. (item and item.name or "items") .. (source and (" from " .. source) or "")
  end
  for _, id in ipairs(quest.useObjects or {}) do
    parts[#parts + 1] = "use " .. (entityName(world, "object", id) or "objects")
  end
  if #(quest.killCreditNpcs or {}) > 0 and #(quest.killNpcs or {}) == 0 then
    parts[#parts + 1] = "complete the objective"
  end
  local text = table.concat(parts, ", ")
  local entry = ctx.questLog[quest.id]
  if entry and entry.objectives and #entry.objectives > 0 then
    local counts = {}
    for _, o in ipairs(entry.objectives) do
      counts[#counts + 1] = (o.done or 0) .. "/" .. (o.need or 0)
    end
    text = text .. " [" .. table.concat(counts, ", ") .. "]"
  end
  return text
end

---One line describing a step.
function StepFormat.Text(step, ctx, world)
  local currentZone = LP.World.ZoneForMap(world, ctx.mapId)
  local where = StepFormat.Where(world, step.point, currentZone)
  if step.kind == K.ACCEPT then
    local who = entityName(world, step.targetKind, step.targetId)
    return "Accept " .. questName(world, step.quest) .. (who and (" from " .. who) or "") .. where
  elseif step.kind == K.OBJECTIVE then
    local quest = world.quests[step.quest] or { id = step.quest }
    return questName(world, step.quest) .. ": " .. objectiveText(ctx, world, quest) .. where
  elseif step.kind == K.TURNIN then
    local who = entityName(world, step.targetKind, step.targetId)
    return "Turn in " .. questName(world, step.quest) .. (who and (" to " .. who) or "") .. where
  elseif step.kind == K.GOTO then
    return "Travel to " .. LP.World.ZoneName(world, step.zone) .. where
  elseif step.kind == K.GRIND and step.gate then
    return "Reach level " .. step.untilLevel .. " for the next quests" .. where
  elseif step.kind == K.GRIND then
    return "Grind until level " .. step.untilLevel .. where
  end
  return tostring(step.key)
end

---The heading for a step in the guide frame: the quest's title, or what to do for other steps.
function StepFormat.Title(step, world)
  if step.kind == K.GOTO then
    return "Travel to " .. LP.World.ZoneName(world, step.zone)
  elseif step.kind == K.GRIND and step.gate then
    return "Reach level " .. step.untilLevel
  elseif step.kind == K.GRIND then
    return "Grind to level " .. step.untilLevel
  elseif step.quest then
    return questName(world, step.quest)
  end
  return tostring(step.key)
end

---The plain instruction under the heading: what to do and where, without repeating the title.
function StepFormat.Instruction(step, ctx, world)
  local currentZone = LP.World.ZoneForMap(world, ctx.mapId)
  local where = StepFormat.Where(world, step.point, currentZone)
  if step.kind == K.ACCEPT then
    local who = entityName(world, step.targetKind, step.targetId)
    return "Accept the quest" .. (who and (" from " .. who) or "") .. where .. "."
  elseif step.kind == K.OBJECTIVE then
    local quest = world.quests[step.quest] or { id = step.quest }
    local text = objectiveText(ctx, world, quest)
    return (text ~= "" and (text:sub(1, 1):upper() .. text:sub(2)) or "Complete the objectives") .. where .. "."
  elseif step.kind == K.TURNIN then
    local who = entityName(world, step.targetKind, step.targetId)
    return "Turn it in" .. (who and (" to " .. who) or "") .. where .. "."
  elseif step.kind == K.GOTO then
    return "Head to " .. LP.World.ZoneName(world, step.zone) .. where .. "."
  elseif step.kind == K.GRIND and step.gate then
    return "The next quests need level " .. step.untilLevel .. ". Kill mobs nearby until you get there."
  elseif step.kind == K.GRIND then
    return "Kill mobs" .. (step.point and (" around" .. where) or "") .. " until you reach level "
      .. step.untilLevel .. "."
  end
  return ""
end

---A short checklist line for a step (no coordinates).
function StepFormat.Short(step, world)
  if step.kind == K.ACCEPT then
    return "Accept " .. questName(world, step.quest)
  elseif step.kind == K.OBJECTIVE then
    return "Do " .. questName(world, step.quest)
  elseif step.kind == K.TURNIN then
    return "Turn in " .. questName(world, step.quest)
  end
  return StepFormat.Title(step, world)
end
