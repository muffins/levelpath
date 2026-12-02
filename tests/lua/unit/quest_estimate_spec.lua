local addon = require("helpers.addon")
local F = require("fixtures.barrens_world")

describe("QuestEstimate", function()
  local LP, Est, world, profiles

  local function estimate(questId, ctxOverrides, opts)
    local ctx = F.context(LP, ctxOverrides)
    return Est.Estimate(ctx, world, profiles, world.quests[questId], opts)
  end

  before_each(function()
    LP = addon.load()
    Est = LP.QuestEstimate
    world = F.world(LP)
    profiles = F.profiles(LP)
  end)

  it("uses the version's quest XP rules (full XP for an on-level quest)", function()
    local e = estimate(201)
    assert.equal(2100, e.questXp)
    assert.equal(201, e.id)
    assert.equal(406, e.zone)
  end)

  it("applies the Forever level penalty for low quests", function()
    -- quest level 19 at player level 26: multiplier 6/10 -> 660 -> rounds to 650
    assert.equal(650, estimate(101).questXp)
  end)

  it("gives no kill XP for gray mobs but counts their time", function()
    local e = estimate(101)
    assert.equal(0, e.killXp)
    assert.equal(8, e.kills)
    assert.is_true(e.seconds > 8 * 12)
  end)

  it("counts default kills for kill and collect objectives", function()
    assert.equal(8, estimate(202).kills)
    assert.equal(8 + 8 * 2, estimate(203).kills)
  end)

  it("treats a completed quest in the log as just a turn-in", function()
    local e = estimate(104, nil, { from = { zone = 17, x = 52, y = 31 } })
    assert.is_true(e.inLog)
    assert.is_true(e.complete)
    assert.equal(0, e.kills)
    assert.equal(1450, e.xp)
    assert.near(Est.DEFAULTS.talkSeconds, e.seconds, 1e-9) -- standing at the finisher
  end)

  it("uses remaining objective counts for an incomplete quest in the log", function()
    local log = { [202] = { complete = false, objectives = { { done = 5, need = 8, finished = false } } } }
    assert.equal(3, estimate(202, { questLog = log }).kills)
  end)

  it("takes longer for Protection than for Arms, and gains the same XP", function()
    local prot = estimate(202)
    local arms = estimate(202, { spec = "ARMS" })
    assert.is_true(prot.seconds > arms.seconds)
    assert.equal(arms.xp, prot.xp)
  end)

  it("finds giver, objective and finisher points", function()
    local p = Est.Points(world, world.quests[103])
    assert.same({ zone = 17, x = 45, y = 40 }, p.giver)
    assert.same({ zone = 17, x = 50, y = 45 }, p.objective)
    assert.same({ zone = 17, x = 45, y = 40 }, p.finisher)
    local none = Est.Points(world, world.quests[701])
    assert.is_nil(none.giver)
    assert.is_nil(none.finisher)
  end)

  it("detects elite kill targets", function()
    assert.is_true(Est.HasEliteTarget(world, world.quests[205]))
    assert.is_false(Est.HasEliteTarget(world, world.quests[202]))
  end)

  it("reports rate as XP per second and never divides by zero", function()
    local e = estimate(202)
    assert.near(e.xp / e.seconds, e.rate, 1e-9)
    assert.is_true(e.seconds >= 1)
  end)
end)

describe("QuestEstimate with item sources", function()
  local LP, world, profiles

  before_each(function()
    LP = addon.load()
    world = F.world(LP)
    profiles = F.profiles(LP)
    -- An item-only quest whose item drops from Stonetalon kobolds.
    world.quests[901] = { id = 901, name = "Candle Run", zoneId = 406, requiredLevel = 20, questLevel = 20,
                          baseXp = 1000, startNpcs = { 1101 }, endNpcs = { 1101 }, collectItems = { 5002 },
                          itemNpcs = { 2102 } }
  end)

  it("places the objective where the item drops and uses that mob's level", function()
    local ctx = F.context(LP)
    local p = LP.QuestEstimate.Points(world, world.quests[901])
    assert.same({ zone = 406, x = 35, y = 65 }, p.objective)
    local e = LP.QuestEstimate.Estimate(ctx, world, profiles, world.quests[901])
    -- Mob XP comes from the level 25.5 kobolds, not the level 20 quest.
    assert.equal(e.kills * profiles.version.mobXP(26, 25.5), e.killXp)
  end)

  it("treats an elite item source as an elite target", function()
    world.npcs[2102].rank = 1
    assert.is_true(LP.QuestEstimate.HasEliteTarget(world, world.quests[901]))
  end)
end)

describe("QuestEstimate for event quests", function()
  local LP, world, profiles

  before_each(function()
    LP = addon.load()
    world = F.world(LP)
    profiles = F.profiles(LP)
    -- Scripted event (special flag 2): the listed "creature" is the friendly NPC you protect.
    world.quests[207] = { id = 207, name = "Guard the Miner", zoneId = 406, requiredLevel = 22, questLevel = 26,
                          baseXp = 2200, specialFlags = 2, startNpcs = { 1101 }, endNpcs = { 1101 }, killNpcs = { 1101 } }
  end)

  it("recognizes the event flag and friendly 'kill' targets", function()
    assert.is_true(LP.QuestEstimate.IsEventQuest(world, world.quests[207]))
    local q = { id = 1, killNpcs = { 1001 } } -- Barrens Giver is friendly
    assert.is_true(LP.QuestEstimate.IsEventQuest(world, q))
    assert.is_false(LP.QuestEstimate.IsEventQuest(world, world.quests[202]))
  end)

  it("costs a flat event time instead of killing the protected NPC", function()
    local e = LP.QuestEstimate.Estimate(F.context(LP), world, profiles, world.quests[207])
    assert.equal(0, e.kills)
    assert.equal(0, e.killXp)
    assert.is_true(e.seconds >= LP.QuestEstimate.DEFAULTS.secondsPerEventObjective)
  end)

  it("is described as an event, never as a kill", function()
    local text = LP.StepFormat.Text({ kind = "OBJECTIVE", quest = 207, key = "OBJECTIVE:207" }, F.context(LP), world)
    assert.equal("Guard the Miner: complete the event at Stonetalon Giver", text)
  end)
end)
