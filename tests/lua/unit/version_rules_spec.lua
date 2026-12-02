local addon = require("helpers.addon")

-- Quest XP expectations follow Questie's QuestieXP.lua (Questie e91f9c36), which is the reference
-- implementation for both Classic and Forever. Mob XP is UNVERIFIED, so only its shape is pinned.
describe("Version rules", function()
  local Classic, Forever

  before_each(function()
    local LP = addon.load()
    Classic = LP.Profiles.Get("version", "classic")
    Forever = LP.Profiles.Get("version", "forever")
  end)

  describe("quest XP", function()
    it("gives full XP up to 5 levels above the quest", function()
      assert.equal(1050, Forever.questXP(1050, 15, 15))
      assert.equal(1050, Forever.questXP(1050, 15, 20))
      assert.equal(1050, Classic.questXP(1050, 15, 20))
    end)

    it("drops 20% per level beyond that", function()
      -- 1050 * 0.8 = 840 -> rounds to 850 (nearest 25 between 500 and 1000)
      assert.equal(850, Classic.questXP(1050, 15, 21))
      assert.equal(625, Classic.questXP(1050, 15, 22)) -- 630 -> 625
      assert.equal(850, Forever.questXP(1050, 15, 21))
    end)

    it("bottoms out at 10% on Classic but 50% on Forever", function()
      assert.equal(110, Classic.questXP(1050, 15, 26)) -- 105 -> 110
      assert.equal(525, Forever.questXP(1050, 15, 26)) -- 525 stays 525
      assert.equal(525, Forever.questXP(1050, 15, 40))
    end)

    it("applies Questie's rounding bands", function()
      local round = Classic.roundQuestXP
      assert.equal(85, round(84))
      assert.equal(390, round(386))
      assert.equal(975, round(980))
      assert.equal(2450, round(2450))
      assert.equal(2500, round(2475))
    end)

    it("gives nothing at max level or for missing data", function()
      assert.equal(0, Forever.questXP(1050, 60, 60))
      assert.equal(0, Forever.questXP(1050, 30, 40, { maxLevel = 40 }))
      assert.equal(0, Forever.questXP(0, 30, 20))
      assert.equal(0, Forever.questXP(nil, 30, 20))
      assert.equal(0, Forever.questXP(500, -1, 20)) -- event quests have level -1
    end)

    it("applies a bonus multiplier after rounding", function()
      assert.equal(1155, Forever.questXP(1050, 15, 15, { bonus = 0.1 }))
    end)
  end)

  describe("gray level", function()
    it("matches the documented bands", function()
      assert.equal(0, Classic.grayLevel(5))
      assert.equal(19, Classic.grayLevel(26))
      assert.equal(31, Classic.grayLevel(39))
      assert.equal(31, Classic.grayLevel(40))
      assert.equal(51, Classic.grayLevel(60))
      assert.equal(Classic.grayLevel(26), Forever.grayLevel(26))
    end)
  end)

  describe("mob XP (unverified formula: shape only)", function()
    it("is zero for gray mobs and at max level", function()
      assert.equal(0, Forever.mobXP(26, 19))
      assert.equal(0, Forever.mobXP(60, 62))
    end)

    it("is positive just above gray and rises with mob level", function()
      local last = 0
      for mobLevel = 20, 30 do
        local xp = Forever.mobXP(26, mobLevel)
        assert.is_true(xp > last, "mob XP should rise at level " .. mobLevel)
        last = xp
      end
    end)

    it("caps the bonus at 4 levels above", function()
      assert.equal(Forever.mobXP(26, 30), Forever.mobXP(26, 35))
    end)

    it("doubles for elites and for rested kills", function()
      local normal = Forever.mobXP(26, 26)
      assert.equal(normal * 2, Forever.mobXP(26, 26, { elite = true }))
      assert.equal(normal * 2, Forever.mobXP(26, 26, { rested = true }))
    end)

    pending("matches real kill XP on Forever (record kills with the session report, then pin values)")
  end)
end)
