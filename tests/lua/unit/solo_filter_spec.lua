-- Solo routing: only quests you can finish on your own are routed. Dungeon and elite quests stay out,
-- including ones already in your log (picked up in town, e.g. dungeon quests from a capital city) and
-- ones given outside a dungeon whose objectives are inside it. Finished ones are still turned in.
local addon = require("helpers.addon")
local F = require("fixtures.barrens_world")

describe("solo filter", function()
  local LP, ZS, profiles, pack, world

  local function consider(id, ctxOverrides)
    local ctx = F.context(LP, ctxOverrides)
    local merged = LP.Util.Merge(ZS.DEFAULTS, nil)
    return ZS.Consider(ctx, world, profiles, world.quests[id], merged)
  end

  local function incomplete()
    return { complete = false, objectives = { { done = 0, need = 8, finished = false } } }
  end

  before_each(function()
    LP = addon.load()
    ZS = LP.ZoneScorer
    profiles = F.profiles(LP)
    pack = F.pack()
    -- A mob that only lives inside Wailing Caverns, and quests given outside that need it.
    pack.npcs[2301] = { id = 2301, name = "Deviate Raptor", minLevel = 18, maxLevel = 19,
                        center = { zone = 718, x = 50, y = 50 } }
    pack.quests[402] = { id = 402, name = "Deviate Hides", zoneId = 17, requiredLevel = 13, questLevel = 18,
                         baseXp = 1500, startNpcs = { 1002 }, endNpcs = { 1002 }, killNpcs = { 2301 } }
    pack.quests[403] = { id = 403, name = "Raptor Parts", zoneId = 17, requiredLevel = 13, questLevel = 20,
                         baseXp = 1500, startNpcs = { 1002 }, endNpcs = { 1002 }, collectItems = { 5001 },
                         itemNpcs = { 2301, 2002 } }
    pack.quests[404] = { id = 404, name = "Deep Raptor Parts", zoneId = 17, requiredLevel = 13, questLevel = 20,
                         baseXp = 1500, startNpcs = { 1002 }, endNpcs = { 1002 }, collectItems = { 5001 },
                         itemNpcs = { 2301 } }
    -- Items that drop from an elite and from a normal mob: soloable; from elites only: not.
    pack.quests[207] = { id = 207, name = "Ogre or Kobold Loot", zoneId = 406, requiredLevel = 22, questLevel = 26,
                         baseXp = 2300, startNpcs = { 1101 }, endNpcs = { 1101 }, collectItems = { 5002 },
                         itemNpcs = { 2103, 2102 } }
    pack.quests[208] = { id = 208, name = "Ogre Loot", zoneId = 406, requiredLevel = 22, questLevel = 26,
                         baseXp = 2300, startNpcs = { 1101 }, endNpcs = { 1101 }, collectItems = { 5002 },
                         itemNpcs = { 2103 } }
    world = LP.World.New(pack, F.geometry())
  end)

  it("skips quests whose objectives are inside a dungeon, even when given outside", function()
    assert.same({ false, ZS.SKIP.INSTANCE }, { consider(402, { level = 18 }) })
    assert.same({ false, ZS.SKIP.INSTANCE }, { consider(404, { level = 18 }) })
  end)

  it("keeps a quest whose items also drop outside the dungeon", function()
    assert.same({ true }, { consider(403, { level = 18 }) })
  end)

  it("treats quest items as elite only when every source is elite", function()
    assert.same({ true }, { consider(207) })
    assert.same({ false, ZS.SKIP.NOT_SOLO }, { consider(208) })
  end)

  it("does not route unfinished dungeon or elite quests that are already in the log", function()
    assert.same({ false, ZS.SKIP.INSTANCE }, { consider(401, { questLog = { [401] = incomplete() } }) })
    assert.same({ false, ZS.SKIP.INSTANCE }, { consider(402, { level = 18, questLog = { [402] = incomplete() } }) })
    assert.same({ false, ZS.SKIP.NOT_SOLO }, { consider(205, { questLog = { [205] = incomplete() } }) })
  end)

  it("does not route unfinished quests in the log that are still far above your level", function()
    assert.same({ false, ZS.SKIP.TOO_HIGH }, { consider(204, { level = 20, questLog = { [204] = incomplete() } }) })
    assert.same({ true }, { consider(204, { level = 27, questLog = { [204] = incomplete() } }) })
  end)

  it("still routes the turn-in of a finished dungeon or elite quest", function()
    local done = { complete = true, objectives = {} }
    assert.same({ true }, { consider(401, { questLog = { [401] = done } }) })
    assert.same({ true }, { consider(205, { questLog = { [205] = done } }) })
  end)

  it("reports the quests in the log it leaves out, for the chat notice", function()
    local ctx = F.context(LP, { level = 19, questLog = { [104] = { complete = true, objectives = {} },
                                                       [402] = incomplete(), [401] = incomplete() } })
    local _, _, skipped = ZS.Rank(ctx, world, profiles, {})
    assert.same({ 401, 402 }, ZS.SkippedInLog(ctx, skipped))
    assert.equal("Not routing 2 quests in your log that need a group (dungeon or elite): "
      .. "Deep in the Caverns, Deviate Hides.", LP.ZoneReport.SkippedLine(world, { 401, 402 }))
    assert.is_nil(LP.ZoneReport.SkippedLine(world, {}))
  end)
end)
