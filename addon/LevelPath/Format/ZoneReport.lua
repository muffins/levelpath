-- Chat text for zone rankings and advice. Pure formatting: no WoW API, so it is unit-tested.
local _, LP = ...

local ZoneReport = {}
LP.ZoneReport = ZoneReport

local floor = math.floor

---41234 -> "41k", 950 -> "950"
function ZoneReport.Short(n)
  if n >= 1000 then
    return floor(n / 1000 + 0.5) .. "k"
  end
  return tostring(floor(n + 0.5))
end

local function minutes(seconds)
  local m = floor(seconds / 60 + 0.5)
  return m <= 0 and "here" or (m .. " min away")
end

---Ranked zone lines, best first.
function ZoneReport.Lines(ranking, world, currentZone, limit)
  local lines = {}
  for i, score in ipairs(ranking) do
    if i > (limit or 5) then
      break
    end
    lines[#lines + 1] = string.format("%d. %s%s: ~%s XP/hour (%d quests, %s)",
      i, LP.World.ZoneName(world, score.zone), score.zone == currentZone and " (you are here)" or "",
      ZoneReport.Short(score.effectiveRate), #score.quests, minutes(score.travelSeconds or 0))
  end
  if #lines == 0 then
    lines[1] = "no zones with quests for your level were found in the data pack"
  end
  return lines
end

local function questNames(world, ids, limit)
  local names = {}
  for i, id in ipairs(ids) do
    if i > limit then
      names[#names + 1] = "+" .. (#ids - limit) .. " more"
      break
    end
    local quest = world.quests[id]
    names[#names + 1] = quest and quest.name or ("quest " .. id)
  end
  return table.concat(names, ", ")
end

---One line of advice, or nil when there is nothing to say.
function ZoneReport.AdviceLine(advice, world)
  if not advice or advice.action ~= "move" then
    return nil
  end
  local best = LP.World.ZoneName(world, advice.best.zone)
  local line
  if advice.current and advice.gainPct then
    line = string.format("%s looks %d%% faster than %s (~%s XP/hour).", best, advice.gainPct,
      LP.World.ZoneName(world, advice.current.zone), ZoneReport.Short(advice.best.effectiveRate))
  else
    line = string.format("Head to %s (~%s XP/hour).", best, ZoneReport.Short(advice.best.effectiveRate))
  end
  if #advice.finishFirst > 0 then
    line = line .. " First finish: " .. questNames(world, advice.finishFirst, 3) .. "."
  end
  return line
end

---A chat line about quests in the log that routes leave out, or nil when there are none.
---@param ids number[] from ZoneScorer.SkippedInLog
function ZoneReport.SkippedLine(world, ids)
  if not ids or #ids == 0 then
    return nil
  end
  local one = #ids == 1
  return string.format("Not routing %d %s in your log that %s a group (dungeon or elite): %s.", #ids,
    one and "quest" or "quests", one and "needs" or "need", questNames(world, ids, 3))
end

---Identifies a recommendation, so the same advice is not announced twice.
function ZoneReport.AdviceKey(advice)
  if not advice or advice.action ~= "move" then
    return advice and advice.action or "none"
  end
  return "move:" .. advice.best.zone
end
