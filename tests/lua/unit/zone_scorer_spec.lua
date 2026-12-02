local addon = require("helpers.addon")
local F = require("fixtures.barrens_world")

describe("ZoneScorer", function()
  local LP, ZS, world, profiles

  local function rank(ctxOverrides, opts)
    return ZS.Rank(F.context(LP, ctxOverrides), world, profiles, opts)
  end

  local function zones(ranking)
    local list = {}
    for i, s in ipairs(ranking) do
      list[i] = s.zone
    end
    return list
  end

  before_each(function()
    LP = addon.load()
    ZS = LP.ZoneScorer
    world = F.world(LP)
    profiles = F.profiles(LP)
  end)

  describe("candidates", function()
    local byZone, skipped
    before_each(function()
      byZone, skipped = ZS.Candidates(F.context(LP), world, profiles)
    end)

    it("leaves out quests that cannot or should not be done, with a reason", function()
      assert.equal(ZS.SKIP.TOO_HIGH, skipped[204])
      assert.equal(ZS.SKIP.NOT_SOLO, skipped[205]) -- elite target
      assert.equal(ZS.SKIP.INSTANCE, skipped[401])
      assert.equal(ZS.SKIP.NOT_ELIGIBLE, skipped[501]) -- Alliance only
      assert.equal(ZS.SKIP.NOT_ELIGIBLE, skipped[601]) -- already completed
      assert.equal(ZS.SKIP.NO_LOCATION, skipped[701]) -- giver not in the data
    end)

    it("groups the rest by zone and keeps quests already in the log", function()
      local ids = {}
      for _, est in ipairs(byZone[17]) do ids[#ids + 1] = est.id end
      table.sort(ids)
      assert.same({ 101, 102, 103, 104 }, ids)
      assert.equal(3, #byZone[406])
      assert.equal(1, #byZone[400])
      assert.is_nil(byZone[718])
    end)
  end)

  it("ranks Stonetalon first for a level 26 in the Barrens, and the Barrens last", function()
    local ranking = rank()
    assert.same({ 406, 400, 17 }, zones(ranking))
    for _, s in ipairs(ranking) do
      assert.is_true(s.effectiveRate > 0)
      assert.is_true(s.effectiveRate <= s.rate)
      assert.is_true(s.seconds >= ZS.DEFAULTS.horizonSeconds)
    end
  end)

  it("picks a zone's quests best-first and fills the rest of the hour with grinding", function()
    local ranking = rank()
    local stonetalon = ranking[1]
    assert.same({ 202, 201, 203 }, stonetalon.quests)
    assert.is_true(stonetalon.grindRate > 0)
    assert.equal(ZS.DEFAULTS.horizonSeconds, stonetalon.seconds)
  end)

  it("never grinds friendly NPCs or elites", function()
    local ctx = F.context(LP)
    local o = { geo = LP.Geography.Options(), grindSearchSeconds = 10 }
    local withMobs = ZS.GrindRate(ctx, world, profiles, 406, o)
    world.npcs[2101].friendlyTo = "AH"
    world.npcs[2102].rank = 1
    assert.is_true(ZS.GrindRate(ctx, world, profiles, 406, o) < withMobs)
    world.npcs[2101].friendlyTo, world.npcs[2102].friendlyTo = "H", "H"
    assert.equal(0, ZS.GrindRate(ctx, world, profiles, 406, o))
  end)

  it("lets travel cost change the answer", function()
    -- At a crawl, the trip out costs more than the better zone gains.
    local ranking = rank(nil, { geo = { runYardsPerSecond = 0.3 } })
    assert.equal(17, ranking[1].zone)
  end)

  it("measures travel to a grind-only zone from its grind spot, not a fixed guess", function()
    -- At a crawl every Stonetalon quest loses to grinding, so no quests are chosen there.
    local ranking = rank(nil, { geo = { runYardsPerSecond = 0.3 } })
    local stonetalon
    for _, s in ipairs(ranking) do
      if s.zone == 406 then stonetalon = s end
    end
    assert.same({}, stonetalon.quests)
    assert.same({ zone = 406, x = 35, y = 65 }, stonetalon.hub) -- the kobolds, the best grind
    assert.is_true(stonetalon.travelSeconds > LP.Geography.DEFAULTS.unknownSeconds)
  end)

  it("is deterministic", function()
    local a, b = rank(), rank()
    assert.same(zones(a), zones(b))
    for i in ipairs(a) do
      assert.equal(a[i].effectiveRate, b[i].effectiveRate)
    end
  end)

  it("calls the checkpoint so long plans can be spread over frames", function()
    local calls = 0
    rank(nil, { checkpoint = function() calls = calls + 1 end, scorer = { checkpointEvery = 2 } })
    assert.is_true(calls > 0)
  end)

  describe("advice", function()
    it("recommends moving to Stonetalon after turning in the finished Barrens quest", function()
      local ranking, byZone = rank()
      local advice = ZS.Advise(ranking, byZone, 17)
      assert.equal("move", advice.action)
      assert.equal(406, advice.best.zone)
      assert.equal(17, advice.current.zone)
      assert.is_true(advice.gainPct > 20)
      assert.same({ 104 }, advice.finishFirst)
    end)

    it("stays when the best zone is within the margin, and moves just past it", function()
      local function ranking(bestRate)
        return { { zone = 406, effectiveRate = bestRate }, { zone = 17, effectiveRate = 10000 } }
      end
      assert.equal("stay", ZS.Advise(ranking(11900), {}, 17).action) -- 19% better
      assert.equal("move", ZS.Advise(ranking(12100), {}, 17).action) -- 21% better
      assert.equal("stay", ZS.Advise(ranking(12100), {}, 17, { scorer = { margin = 0.5 } }).action)
    end)

    it("moves from a zone with nothing to do, without a percentage", function()
      local ranking, byZone = rank({ mapId = 1454, x = 50, y = 50 }) -- standing in Orgrimmar
      local advice = ZS.Advise(ranking, byZone, 1637)
      assert.equal("move", advice.action)
      assert.is_nil(advice.current)
      assert.is_nil(advice.gainPct)
    end)

    it("says stay when already in the best zone, and none when nothing is known", function()
      local ranking, byZone = rank({ mapId = 1442, x = 40, y = 60 })
      assert.equal("stay", ZS.Advise(ranking, byZone, 406).action)
      assert.equal("none", ZS.Advise({}, {}, 17).action)
    end)
  end)

  it("works without measured geometry (unknown travel times)", function()
    world = F.world(LP, {})
    local ranking = rank()
    assert.is_true(#ranking >= 3)
    assert.equal(406, ranking[1].zone)
  end)
end)
