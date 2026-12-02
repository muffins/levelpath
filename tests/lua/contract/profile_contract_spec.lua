-- Every registered profile must pass these, so a new class or faction is tested the moment it is
-- registered. Add sample contexts here rather than per-profile copies of these checks.
local addon = require("helpers.addon")

local LP = addon.load()
local Registry = LP.Profiles

local function sampleContexts(classProfile)
  local contexts = {}
  local specs = { false }
  for _, spec in ipairs(classProfile.specs) do specs[#specs + 1] = spec end
  for _, spec in ipairs(specs) do
    for _, level in ipairs({ 1, 10, 26, 45, 59 }) do
      contexts[#contexts + 1] = LP.Context.New({
        version = "forever", faction = "Horde", raceId = 6, classToken = classProfile.id, classId = 1,
        spec = spec or nil, level = level, xp = 0, xpMax = 1000,
      })
    end
  end
  return contexts
end

describe("class profile contract", function()
  for _, profile in ipairs(Registry.All("class")) do
    describe(profile.id, function()
      it("passes contract validation", function()
        local ok, errors = Registry.Validate("class", profile)
        assert.is_true(ok, table.concat(errors or {}, "; "))
      end)

      it("lists specs as upper-case tokens", function()
        for _, spec in ipairs(profile.specs) do
          assert.matches("^[A-Z_]+$", spec)
        end
      end)

      it("returns sane numbers for every spec and level", function()
        for _, ctx in ipairs(sampleContexts(profile)) do
          for _, offset in ipairs({ -10, -3, 0, 2, 5 }) do
            local mobLevel = math.max(1, ctx.level + offset)
            for _, elite in ipairs({ false, true }) do
              local ttk = profile.killSeconds(ctx, { level = mobLevel, elite = elite })
              assert.is_true(ttk > 0 and ttk <= 600, "killSeconds out of range: " .. ttk)
            end
            local pull = profile.maxSafePull(ctx, mobLevel)
            assert.is_true(pull >= 1 and pull <= 10 and pull % 1 == 0, "maxSafePull out of range")
          end
          assert.equal(0, profile.downtimeSeconds(ctx, 0))
          local down = profile.downtimeSeconds(ctx, 10)
          assert.is_true(down >= 0 and down <= 6000)
          assert.is_boolean(profile.canSolo(ctx, { level = ctx.level }))
          assert.is_false(profile.canSolo(ctx, { level = ctx.level, group = true }))
          for _, kind in ipairs({ "weapon", "shield", "armor", "other", "unknown-kind" }) do
            local value = profile.rewardValue(ctx, { kind = kind, isUpgrade = true })
            assert.is_true(value >= 0, "rewardValue negative for " .. kind)
            assert.equal(0, profile.rewardValue(ctx, { kind = kind, isUpgrade = false }))
          end
          assert.equal(0, profile.rewardValue(ctx, nil))
        end
      end)

      it("makes higher mobs slower to kill and elites slower than normals", function()
        local ctx = sampleContexts(profile)[3]
        assert.is_true(profile.killSeconds(ctx, { level = ctx.level + 3 }) > profile.killSeconds(ctx, { level = ctx.level }))
        assert.is_true(profile.killSeconds(ctx, { level = ctx.level, elite = true }) > profile.killSeconds(ctx, { level = ctx.level }))
      end)
    end)
  end
end)

describe("faction profile contract", function()
  for _, profile in ipairs(Registry.All("faction")) do
    it(profile.id .. " passes validation and only lists its own races", function()
      assert.is_true((Registry.Validate("faction", profile)))
      assert.is_true(#profile.raceIds > 0)
      for _, id in ipairs(profile.raceIds) do
        assert.equal(profile.id, LP.Races.Get(id).faction)
      end
      assert.matches("^[AH]$", profile.friendlyToken)
    end)
  end
end)

describe("version profile contract", function()
  for _, profile in ipairs(Registry.All("version")) do
    it(profile.id .. " passes validation and returns sane XP", function()
      assert.is_true((Registry.Validate("version", profile)))
      for level = 1, profile.maxLevel - 1 do
        assert.is_true(profile.grayLevel(level) < level)
        assert.is_true(profile.questXP(1000, level, level) > 0)
        assert.is_true(profile.mobXP(level, level) > 0)
      end
      assert.equal(0, profile.questXP(1000, profile.maxLevel, profile.maxLevel))
    end)
  end
end)
