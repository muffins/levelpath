from conftest import ZONES_AREA_TO_UIMAP, ZONES_DUNGEONS, ZONES_SUBZONES
from levelpath_pipeline.zones import (
    ZoneData,
    load_zones,
    parse_area_to_uimap,
    parse_blocks,
    parse_dungeons,
    parse_subzones,
)


def test_parse_blocks_reads_each_named_block():
    blocks = parse_blocks(ZONES_AREA_TO_UIMAP)
    assert set(blocks) == {"areaIdToUiMapIdOverride", "areaIdToUiMapId"}
    assert (331, 1440, "Ashenvale") in blocks["areaIdToUiMapId"]


def test_override_wins_but_names_come_from_the_main_table():
    ui_map, names = parse_area_to_uimap(ZONES_AREA_TO_UIMAP)
    assert ui_map[17] == 1413
    assert names[17] == "The Barrens"
    assert 0 not in ui_map  # zero means "no map"
    assert 0 not in names  # notes on override-only rows are not names


def test_subzones_merge_override():
    assert parse_subzones(ZONES_SUBZONES) == {380: 17, 381: 380}


def test_dungeons_include_alternative_ids():
    assert parse_dungeons(ZONES_DUNGEONS) == {491: "Razorfen Kraul", 1717: "Razorfen Kraul", 718: "Wailing Caverns"}


def test_parent_follows_chains_and_survives_cycles():
    zones = ZoneData(parents={381: 380, 380: 17, 5: 6, 6: 5, 9: 0})
    assert zones.parent(381) == 17
    assert zones.parent(17) == 17
    assert zones.parent(5) in (5, 6)
    assert zones.parent(9) == 9


def test_is_instance_checks_the_area_and_its_parent():
    zones = ZoneData(parents={2000: 718}, instances={718: "Wailing Caverns"})
    assert zones.is_instance(718)
    assert zones.is_instance(2000)
    assert not zones.is_instance(17)


def test_load_zones(questiedb):
    zones = load_zones(questiedb)
    assert zones.ui_map[331] == 1440
    assert zones.parent(381) == 17
    assert zones.is_instance(718)
