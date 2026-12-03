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

  it("describes accept and turn-in steps with the NPC", function()
    local c = F.context(LP)
    assert.equal("Accept Kobold Camp from Stonetalon Giver (Stonetalon Mountains 40, 60)",
      S.Text(step("ACCEPT", 202, { targetKind = "npc", targetId = 1101, point = { zone = 406, x = 40, y = 60 } }), c, world))
    assert.equal("Turn in Harpy Raiders Again to Barrens Giver (52, 31)",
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
    assert.equal("Travel to Stonetalon Mountains (Stonetalon Mountains 40, 60)",
      S.Text({ kind = "GOTO", key = "GOTO:406", zone = 406, point = { zone = 406, x = 40, y = 60 } }, c, world))
    assert.equal("Grind until level 27", S.Text({ kind = "GRIND", key = "GRIND:27", untilLevel = 27 }, c, world))
  end)

  it("splits a step into a title and a plain instruction for the guide frame", function()
    local c = F.context(LP)
    local accept = step("ACCEPT", 202, { targetKind = "npc", targetId = 1101, point = { zone = 406, x = 40, y = 60 } })
    assert.equal("Kobold Camp", S.Title(accept, world))
    assert.equal("Accept the quest from Stonetalon Giver (Stonetalon Mountains 40, 60).", S.Instruction(accept, c, world))
    assert.equal("Accept Kobold Camp", S.Short(accept, world))

    local turnin = step("TURNIN", 104, { targetKind = "npc", targetId = 1001, point = { zone = 17, x = 52, y = 31 } })
    assert.equal("Turn it in to Barrens Giver (52, 31).", S.Instruction(turnin, c, world))
    assert.equal("Turn in Harpy Raiders Again", S.Short(turnin, world))

    local objective = step("OBJECTIVE", 203)
    assert.equal("Kill Kobold, collect Kobold Candle from Kobold.", S.Instruction(objective, c, world))
    assert.equal("Do Kobold Candles", S.Short(objective, world))

    local travel = { kind = "GOTO", key = "GOTO:406", zone = 406, point = { zone = 406, x = 40, y = 60 } }
    assert.equal("Travel to Stonetalon Mountains", S.Title(travel, world))
    assert.equal("Head to Stonetalon Mountains (Stonetalon Mountains 40, 60).", S.Instruction(travel, c, world))

    local grind = { kind = "GRIND", key = "GRIND:27", untilLevel = 27 }
    assert.equal("Grind to level 27", S.Title(grind, world))
    assert.equal("Kill mobs until you reach level 27.", S.Instruction(grind, c, world))
  end)

  it("falls back to IDs for unknown quests and NPCs", function()
    assert.equal("Accept quest 9999", S.Text(step("ACCEPT", 9999), F.context(LP), world))
  end)
end)
