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

  it("requires a pack", function()
    assert.has_error(function() LP.World.New(nil) end)
  end)
end)
