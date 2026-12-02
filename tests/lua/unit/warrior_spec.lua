local addon = require("helpers.addon")

describe("Warrior profile", function()
  local LP, warrior

  local function ctx(spec, level)
    return LP.Context.New({
      version = "forever", faction = "Horde", raceId = 6, classToken = "WARRIOR", classId = 1,
      spec = spec, level = level or 26, xp = 0, xpMax = 1000,
    })
  end

  before_each(function()
    LP = addon.load()
    warrior = LP.Profiles.Get("class", "WARRIOR")
  end)

  it("lists specs in talent-tab order", function()
    assert.same({ "ARMS", "FURY", "PROTECTION" }, warrior.specs)
  end)

  it("Protection kills slower than Arms on the same mob", function()
    local mob = { level = 26 }
    assert.is_true(warrior.killSeconds(ctx("PROTECTION"), mob) > warrior.killSeconds(ctx("ARMS"), mob))
  end)

  it("Protection can pull at least as many mobs as Arms", function()
    for _, mobLevel in ipairs({ 24, 26, 28 }) do
      assert.is_true(warrior.maxSafePull(ctx("PROTECTION"), mobLevel) >= warrior.maxSafePull(ctx("ARMS"), mobLevel))
    end
  end)

  it("Protection has less downtime than Arms", function()
    assert.is_true(warrior.downtimeSeconds(ctx("PROTECTION"), 10) < warrior.downtimeSeconds(ctx("ARMS"), 10))
  end)

  it("values a shield upgrade for Protection but not for Arms", function()
    local shield = { kind = "shield", isUpgrade = true }
    assert.is_true(warrior.rewardValue(ctx("PROTECTION"), shield) > warrior.rewardValue(ctx("ARMS"), shield))
    assert.equal(0, warrior.rewardValue(ctx("ARMS"), shield))
  end)

  it("uses the warrior defaults when no spec is known", function()
    assert.equal(warrior.killSeconds(ctx(nil), { level = 26 }), warrior.killSeconds(ctx("FURY"), { level = 26 }))
  end)

  it("only solos elite quests well below your level", function()
    assert.is_false(warrior.canSolo(ctx("PROTECTION"), { level = 25, elite = true }))
    assert.is_true(warrior.canSolo(ctx("PROTECTION"), { level = 21, elite = true }))
    assert.is_true(warrior.canSolo(ctx("PROTECTION"), { level = 28 }))
  end)
end)
