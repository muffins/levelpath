local addon = require("helpers.addon")

describe("Eligibility", function()
  local LP, E, R

  local function ctx(overrides)
    local f = {
      version = "forever", faction = "Horde", raceId = 6, classToken = "WARRIOR", classId = 1,
      level = 26, xp = 0, xpMax = 1000,
      completed = { [100] = true, [101] = true },
      questLog = { [200] = { complete = false, objectives = {} } },
    }
    for k, v in pairs(overrides or {}) do f[k] = v end
    return LP.Context.New(f)
  end

  local function quest(overrides)
    local q = { id = 1, requiredLevel = 20, questLevel = 25 }
    for k, v in pairs(overrides or {}) do q[k] = v end
    return q
  end

  local function check(q, c)
    return E.Check(c or ctx(), quest(q))
  end

  before_each(function()
    LP = addon.load()
    E = LP.Eligibility
    R = E.REASONS
  end)

  it("accepts a plain quest at the right level", function()
    assert.same({ true, nil }, { check({}) })
  end)

  it("rejects completed quests and quests already in the log", function()
    assert.same({ false, R.COMPLETED }, { check({ id = 100 }) })
    assert.same({ false, R.IN_LOG }, { check({ id = 200 }) })
  end)

  it("checks race masks, including Forever's 64-bit Horde mask", function()
    assert.same({ true, nil }, { check({ requiredRaces = 8589934770 }) }) -- all Horde + Skyborne Horde
    assert.same({ false, R.RACE }, { check({ requiredRaces = 77 }) }) -- classic all-Alliance
    assert.same({ false, R.RACE }, { check({ requiredRaces = 4294967296 }) }) -- Skyborne Alliance only
    assert.same({ true, nil }, { check({ requiredRaces = 0 }) })
  end)

  it("checks class masks", function()
    assert.same({ true, nil }, { check({ requiredClasses = 1 }) }) -- warrior
    assert.same({ false, R.CLASS }, { check({ requiredClasses = 128 }) }) -- mage
  end)

  it("checks minimum and maximum level", function()
    assert.same({ false, R.LEVEL_LOW }, { check({ requiredLevel = 27 }) })
    assert.same({ true, nil }, { check({ requiredLevel = 26 }) })
    assert.same({ false, R.LEVEL_HIGH }, { check({ requiredMaxLevel = 25 }) })
    assert.same({ true, nil }, { check({ requiredMaxLevel = 0 }) })
  end)

  it("needs any one single prerequisite", function()
    assert.same({ true, nil }, { check({ preQuestSingle = { 999, 101 } }) })
    assert.same({ false, R.PREREQ }, { check({ preQuestSingle = { 998, 999 } }) })
  end)

  it("needs every group prerequisite", function()
    assert.same({ true, nil }, { check({ preQuestGroup = { 100, 101 } }) })
    assert.same({ false, R.PREREQ }, { check({ preQuestGroup = { 100, 999 } }) })
  end)

  it("blocks exclusive quests that are done or active", function()
    assert.same({ false, R.EXCLUSIVE }, { check({ exclusiveTo = { 100 } }) })
    assert.same({ false, R.EXCLUSIVE }, { check({ exclusiveTo = { 200 } }) })
    assert.same({ true, nil }, { check({ exclusiveTo = { 999 } }) })
  end)

  it("blocks a quest once a later quest in its chain is active or done", function()
    assert.same({ false, R.CHAIN_DONE }, { check({ nextQuestInChain = 101 }) })
    assert.same({ false, R.CHAIN_DONE }, { check({ nextQuestInChain = 200 }) })
    assert.same({ true, nil }, { check({ nextQuestInChain = 999 }) })
  end)

  it("needs the parent quest in the log", function()
    assert.same({ true, nil }, { check({ parentQuest = 200 }) })
    assert.same({ false, R.PARENT }, { check({ parentQuest = 100 }) })
  end)

  it("treats profession and reputation requirements as unavailable for now", function()
    assert.same({ false, R.SKILL }, { check({ requiredSkill = { 185, 50 } }) })
    assert.same({ false, R.REPUTATION }, { check({ requiredMinRep = { 81, 3000 } }) })
  end)

  it("filters a list, keeping order", function()
    local list = { quest({ id = 1 }), quest({ id = 100 }), quest({ id = 3 }), quest({ id = 4, requiredLevel = 40 }) }
    local ids = {}
    for _, q in ipairs(E.Filter(ctx(), list)) do ids[#ids + 1] = q.id end
    assert.same({ 1, 3 }, ids)
  end)
end)
