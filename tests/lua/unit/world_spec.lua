local addon = require("helpers.addon")
local F = require("fixtures.barrens_world")

describe("World", function()
  local LP, world

  before_each(function()
    LP = addon.load()
    world = F.world(LP)
  end)

  it("indexes zones by UiMap ID", function()
    assert.equal(17, LP.World.ZoneForMap(world, 1413))
    assert.equal(406, LP.World.ZoneForMap(world, 1442))
    assert.is_nil(LP.World.ZoneForMap(world, 1))
    assert.is_nil(LP.World.ZoneForMap(world, nil))
  end)

  it("lists quest IDs in order and NPCs by zone", function()
    assert.equal(101, world.questIds[1])
    assert.same({ 1101, 2101, 2102, 2103 }, world.npcsByZone[406])
  end)

  it("names zones, with a fallback", function()
    assert.equal("The Barrens", LP.World.ZoneName(world, 17))
    assert.equal("zone 42", LP.World.ZoneName(world, 42))
  end)

  it("identifies the data it was built from", function()
    local pack = F.pack()
    pack.meta.source = { questiedb = "8c4574e" }
    pack.meta.counts = { quests = 3962 }
    assert.equal("8c4574e:3962", LP.World.PackId(LP.World.New(pack)))
    assert.equal("unknown:15", LP.World.PackId(world)) -- the fixture has no source: falls back to its size
  end)

  it("requires a pack", function()
    assert.has_error(function() LP.World.New(nil) end)
  end)
end)
