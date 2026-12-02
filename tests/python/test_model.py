from levelpath_pipeline.model import (
    build_dataset,
    faction_mask,
    normalize_spawns,
    quest_available_to_faction,
    select_pack,
)
from levelpath_pipeline.questiedb_export import load_export_dir
from levelpath_pipeline.questxp import load_questxp


def dataset(questiedb):
    tables = load_export_dir(questiedb / "src/corrections/Forever/combined")
    return build_dataset(tables, load_questxp(questiedb))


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
    assert sorted(pack.quests) == [2, 9002, 9003]  # 867 is level 15, 9001 is Alliance, 9004 is level 32
    assert 9100 not in pack.npcs
    assert {12696, 9101, 9200, 9203} <= set(pack.npcs)
    assert 3449 not in pack.npcs


def test_select_pack_keeps_extra_quests_and_unknown_levels(questiedb):
    data = dataset(questiedb)
    data.quests[9004]["questLevel"] = 0
    pack = select_pack(data, "Horde", (20, 30), extra_quests=[867])
    assert {867, 9004} <= set(pack.quests)
    assert 9300 in pack.objects
