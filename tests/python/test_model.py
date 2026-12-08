from levelpath_pipeline.model import (
    annotate,
    build_dataset,
    faction_mask,
    normalize_spawns,
    quest_available_to_faction,
    select_pack,
    spawn_center,
    zone_name,
)
from levelpath_pipeline.questiedb_export import load_export_dir
from levelpath_pipeline.questxp import load_questxp
from levelpath_pipeline.zones import ZoneData, load_zones


def dataset(questiedb):
    tables = load_export_dir(questiedb / "src/corrections/Forever/combined")
    return annotate(build_dataset(tables, load_questxp(questiedb)), load_zones(questiedb))


def test_faction_masks_match_questiedb():
    # QuestieDB's Forever ALL_HORDE = classic Horde (178) + Skyborne Horde (2^33).
    assert faction_mask("Horde") == 178 + 2**33 == 8589934770
    assert faction_mask("Alliance") == 77 + 2**32


def test_normalizes_a_real_quest(questiedb):
    q = dataset(questiedb).quests[867]
    assert q["name"] == "Harpy Raiders"
    assert q["startNpcs"] == [3449]
    assert q["endNpcs"] == [3449]
    assert q["collectItems"] == [5064]
    assert q["killNpcs"] == []
    assert q["requiredLevel"] == 12
    assert q["questLevel"] == 15
    assert q["nextQuestInChain"] == 875
    assert q["baseXp"] == 1050
    assert q["xpLevel"] == 15


def test_item_started_quest(questiedb):
    q = dataset(questiedb).quests[2]
    assert q["startItems"] == [16305]
    assert q["startNpcs"] == []
    assert q["preQuestSingle"] == [6383]


def test_objectives_prereqs_and_kill_credit(questiedb):
    q = dataset(questiedb).quests[9002]
    assert q["killNpcs"] == [9200]
    assert q["killCreditNpcs"] == [9201, 9202, 9203]
    assert q["preQuestSingle"] == [867]
    assert q["exclusiveTo"] == [9003]
    assert q["baseXp"] == 1750


def test_object_started_quest_and_missing_xp(questiedb):
    q = dataset(questiedb).quests[9004]
    assert q["startObjects"] == [9300]
    assert q["baseXp"] == 0


def test_spawns_drop_phase_and_invalid_points():
    assert normalize_spawns({17: [[43.5, 24.1], [44.0, 25.0, 1], [-1, -1]]}) == {17: [[43.5, 24.1], [44.0, 25.0]]}
    assert normalize_spawns(None) == {}
    assert normalize_spawns({17: []}) == {}


def test_faction_availability():
    assert quest_available_to_faction({"requiredRaces": 0}, "Horde")
    assert quest_available_to_faction({"requiredRaces": 8589934770}, "Horde")
    assert not quest_available_to_faction({"requiredRaces": 4294967373}, "Horde")
    assert quest_available_to_faction({"requiredRaces": 2**33}, "Horde")  # Skyborne Horde only


def test_select_pack_filters_faction_and_levels_and_pulls_references(questiedb):
    pack = select_pack(dataset(questiedb), "Horde", (20, 30))
    assert sorted(pack.quests) == [2, 9002, 9003, 9007, 9008]  # 867: level 15; 9001: Alliance; 9004: level 32
    assert 9100 not in pack.npcs
    assert {12696, 9101, 9200, 9203} <= set(pack.npcs)
    assert 3449 not in pack.npcs


def test_select_pack_keeps_extra_quests_and_unknown_levels(questiedb):
    data = dataset(questiedb)
    data.quests[9004]["questLevel"] = 0
    pack = select_pack(data, "Horde", (20, 30), extra_quests=[867])
    assert {867, 9004} <= set(pack.quests)
    assert 9300 in pack.objects


def test_spawn_center_uses_the_zone_with_most_points():
    spawns = {17: [[10, 10], [20, 30]], 331: [[50, 50]]}
    assert spawn_center(spawns) == {"zone": 17, "x": 15.0, "y": 20.0}
    assert spawn_center({380: [[1, 1]]}, parent=lambda z: 17) == {"zone": 17, "x": 1.0, "y": 1.0}
    assert spawn_center({}) is None


def test_annotate_assigns_quest_zones(questiedb):
    data = dataset(questiedb)
    assert data.quests[9002]["zoneId"] == 17  # from zoneOrSort
    assert data.quests[2]["zoneId"] == 331
    assert data.quests[9004]["zoneId"] == 17  # no zoneOrSort: from the starting object's spawns
    assert data.npcs[9101]["center"] == {"zone": 17, "x": 45.0, "y": 40.0}  # sub-zone 380 -> The Barrens
    assert data.quests[9002]["inInstance"] is False
    assert data.quests[9007]["inInstance"] is True  # Wailing Caverns


def test_annotate_builds_the_zone_table(questiedb):
    zones = dataset(questiedb).zones
    assert zones[17] == {"id": 17, "uiMapId": 1413, "name": "The Barrens", "instance": False}
    assert zones[718]["instance"] is True
    assert zones[718]["name"] == "Wailing Caverns"  # not "Referenced dungeon area 718"
    assert 380 not in zones  # sub-zones are folded into their parent


def test_zone_names_drop_arrows_and_name_dungeons():
    zones = ZoneData(names={1: "The Shaper's Terrace -> Un'Goro Crater", 718: "Referenced dungeon area",
                            17: "The Barrens"}, instances={718: "Wailing Caverns", 999: "Deep Dungeon"})
    assert zone_name(zones, 1) == "The Shaper's Terrace"
    assert zone_name(zones, 718) == "Wailing Caverns"
    assert zone_name(zones, 999) == "Deep Dungeon"  # no area->UiMap name at all
    assert zone_name(zones, 17) == "The Barrens"
    assert zone_name(zones, 5) is None


def test_select_pack_keeps_only_used_zones(questiedb):
    pack = select_pack(dataset(questiedb), "Horde", (20, 30))
    assert set(pack.zones) == {17, 331, 718}


def test_item_sources_prefer_the_quests_own_zone(questiedb):
    q = dataset(questiedb).quests[867]  # zone 17; Senani (12696) drops it too, but stands in Ashenvale
    assert q["itemNpcs"] == [5064]
    assert q["itemObjects"] == [9301]


def test_item_sources_fall_back_to_anywhere_and_are_capped(questiedb, monkeypatch):
    from levelpath_pipeline import model
    data = dataset(questiedb)
    data.npcs[5064]["center"]["zone"] = 331  # move the Slayers out of the quest's zone
    monkeypatch.setattr(model, "MAX_ITEM_SOURCES", 1)
    assert model._item_sources(data, data.quests[867], "npcDrops", data.npcs) == [5064]


def test_select_pack_carries_item_sources_and_names(questiedb):
    pack = select_pack(dataset(questiedb), "Horde", (10, 20))
    assert 867 in pack.quests
    assert 5064 in pack.npcs and 9301 in pack.objects
    assert pack.items == {5064: {"id": 5064, "name": "Witchwing Talon"}}


def test_item_sources_follow_containers(questiedb):
    q = dataset(questiedb).quests[9008]
    assert q["itemNpcs"] == [9200]  # Bristlebacks drop the pouch the charm comes out of
