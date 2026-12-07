local addon = require("helpers.addon")
local F = require("fixtures.barrens_world")

describe("StepFormat", function()
  local LP, S, world

  local function step(kind, quest, extra)
    local s = { kind = kind, quest = quest, key = kind .. ":" .. tostring(quest) }
    for k, v in pairs(extra or {}) do s[k] = v end
    return s
  end

  before_each(function()
    LP = addon.load()
    S = LP.StepFormat
    world = F.world(LP)
  end)

  it("writes coordinates, with the zone name only when it is another zone", function()
    assert.equal(" (52, 31)", S.Where(world, { zone = 17, x = 51.6, y = 31.2 }, 17))
    assert.equal(" (Stonetalon Mountains 40, 60)", S.Where(world, { zone = 406, x = 40, y = 60 }, 17))
    assert.equal("", S.Where(world, nil, 17))
  end)

  it("describes accept and turn-in steps with the NPC and where they stand", function()
    local c = F.context(LP)
    assert.equal("Accept Kobold Camp from Stonetalon Giver in central Stonetalon Mountains (40, 60)",
      S.Text(step("ACCEPT", 202, { targetKind = "npc", targetId = 1101, point = { zone = 406, x = 40, y = 60 } }), c, world))
    assert.equal("Turn in Harpy Raiders Again to Barrens Giver at Crossroads (52, 31)",
      S.Text(step("TURNIN", 104, { targetKind = "npc", targetId = 1001, point = { zone = 17, x = 52, y = 31 } }), c, world))
  end)

  it("describes objectives, with live counts from the quest log", function()
    local c = F.context(LP, { questLog = { [203] = { complete = false,
      objectives = { { done = 3, need = 8 }, { done = 1, need = 6 } } } } })
    assert.equal("Kobold Candles: kill Kobold, collect Kobold Candle from Kobold [3/8, 1/6]",
      S.Text(step("OBJECTIVE", 203), c, world))
    assert.equal("Kobold Camp: kill Kobold", S.Text(step("OBJECTIVE", 202), F.context(LP), world))
  end)

  it("describes travel and grinding", function()
    local c = F.context(LP)
    assert.equal("Travel to Stonetalon Mountains (40, 60)",
      S.Text({ kind = "GOTO", key = "GOTO:406", zone = 406, point = { zone = 406, x = 40, y = 60 } }, c, world))
    assert.equal("Grind until level 27", S.Text({ kind = "GRIND", key = "GRIND:27", untilLevel = 27 }, c, world))
  end)

  it("splits a step into a title and a plain instruction for the guide frame", function()
    local c = F.context(LP)
    local accept = step("ACCEPT", 202, { targetKind = "npc", targetId = 1101, point = { zone = 406, x = 40, y = 60 } })
    assert.equal("Kobold Camp", S.Title(accept, world))
    assert.equal("Accept the quest from Stonetalon Giver in central Stonetalon Mountains (40, 60).",
      S.Instruction(accept, c, world))
    assert.equal("Accept Kobold Camp", S.Short(accept, world))

    local turnin = step("TURNIN", 104, { targetKind = "npc", targetId = 1001, point = { zone = 17, x = 52, y = 31 } })
    assert.equal("Turn it in to Barrens Giver at Crossroads (52, 31).", S.Instruction(turnin, c, world))
    assert.equal("Turn in Harpy Raiders Again", S.Short(turnin, world))

    local objective = step("OBJECTIVE", 203)
    assert.equal("Kill Kobold, collect Kobold Candle from Kobold.", S.Instruction(objective, c, world))
    assert.equal("Do Kobold Candles", S.Short(objective, world))

    local travel = { kind = "GOTO", key = "GOTO:406", zone = 406, point = { zone = 406, x = 40, y = 60 } }
    assert.equal("Travel to Stonetalon Mountains", S.Title(travel, world))
    assert.equal("Head to Stonetalon Mountains (40, 60).", S.Instruction(travel, c, world))

    local grind = { kind = "GRIND", key = "GRIND:27", untilLevel = 27 }
    assert.equal("Grind to level 27", S.Title(grind, world))
    assert.equal("Kill mobs until you reach level 27.", S.Instruction(grind, c, world))
  end)

  it("names the town or area for objectives and travel too", function()
    local c = F.context(LP)
    local objective = step("OBJECTIVE", 102, { point = { zone = 17, x = 52, y = 40 } })
    assert.equal("Kill Raptor near Crossroads (52, 40).", S.Instruction(objective, c, world))
    local travel = { kind = "GOTO", key = "GOTO:17", zone = 17, point = { zone = 17, x = 52, y = 30 } }
    assert.equal("Head to Crossroads in The Barrens (52, 30).", S.Instruction(travel, F.context(LP, { mapId = 1442 }), world))
    local grind = { kind = "GRIND", key = "GRIND:27", untilLevel = 27, point = { zone = 406, x = 35, y = 65 } }
    assert.equal("Kill mobs in central Stonetalon Mountains (35, 65) until you reach level 27.",
      S.Instruction(grind, c, world))
  end)

  it("uses the area name the game gives for a spot when there is one", function()
    local c = F.context(LP)
    local objective = step("OBJECTIVE", 102, { point = { zone = 17, x = 45, y = 38 } })
    local places = function(point)
      return point.x == 45 and "The Forgotten Pools" or nil
    end
    assert.equal("Kill Raptor in the Forgotten Pools (45, 38).", S.Instruction(objective, c, world, places))
    assert.equal("Raptor Thieves: kill Raptor in the Forgotten Pools (45, 38)", S.Text(objective, c, world, places))
  end)

  it("falls back to IDs for unknown quests and NPCs", function()
    assert.equal("Accept quest 9999", S.Text(step("ACCEPT", 9999), F.context(LP), world))
  end)
end)
