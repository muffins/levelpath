-- Text for route steps. Pure formatting: no WoW API, so it is unit-tested.
--
-- Locations read "at Crossroads (52, 31)", "in the Forgotten Pools (45, 38)" or
-- "in central Stonetalon Mountains (40, 60)" (Format/Place.lua). Functions that write a location take
-- an optional `places(point)` that returns the game's name for the area at a spot (Adapters/Places.lua).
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

---Place description and the coordinates that go with it ("(52, 31)", or "(Stonetalon Mountains 40, 60)"
---in another zone unless the place already names the zone).
local function placeAndCoords(world, point, currentZone, places)
  local place = LP.Place.Describe(world, point, places and places(point) or nil)
  local coords = floor(point.x + 0.5) .. ", " .. floor(point.y + 0.5)
  if point.zone ~= currentZone and not place.namesZone then
    coords = LP.World.ZoneName(world, point.zone) .. " " .. coords
  end
  return place, " (" .. coords .. ")"
end

---" at Crossroads (52, 31)", " in central Stonetalon Mountains (40, 60)", "" when unknown.
function StepFormat.Location(world, point, currentZone, places)
  if not point then
    return ""
  end
  local place, coords = placeAndCoords(world, point, currentZone, places)
  return " " .. place.phrase .. coords
end

---", Crossroads (52, 31)", ", near Crossroads (52, 40)": the place as a label after a name.
function StepFormat.Label(world, point, currentZone, places)
  if not point then
    return ""
  end
  local place, coords = placeAndCoords(world, point, currentZone, places)
  return ", " .. place.name .. coords
end

---Where a travel step goes: "Crossroads in The Barrens (52, 30)", or just the zone and coordinates.
local function destination(world, step, currentZone, places)
  local zoneName = LP.World.ZoneName(world, step.zone)
  if not step.point then
    return zoneName
  end
  local place = LP.Place.Describe(world, step.point, places and places(step.point) or nil)
  local coords = " (" .. floor(step.point.x + 0.5) .. ", " .. floor(step.point.y + 0.5) .. ")"
  if place.namesZone or step.point.zone ~= step.zone then
    return zoneName .. (step.point.zone == step.zone and coords or StepFormat.Where(world, step.point, currentZone))
  end
  return place.name:gsub("^the ", "The ") .. " in " .. zoneName .. coords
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
---@param places fun(point): string|nil optional area names from the game
function StepFormat.Text(step, ctx, world, places)
  local currentZone = LP.World.ZoneForMap(world, ctx.mapId)
  local where = StepFormat.Location(world, step.point, currentZone, places)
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
    return "Travel to " .. destination(world, step, currentZone, places)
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
---@param places fun(point): string|nil optional area names from the game
function StepFormat.Instruction(step, ctx, world, places)
  local currentZone = LP.World.ZoneForMap(world, ctx.mapId)
  local where = StepFormat.Location(world, step.point, currentZone, places)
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
    return "Head to " .. destination(world, step, currentZone, places) .. "."
  elseif step.kind == K.GRIND and step.gate then
    return "The next quests need level " .. step.untilLevel .. ". Kill mobs nearby until you get there."
  elseif step.kind == K.GRIND then
    return "Kill mobs" .. where .. " until you reach level "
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
