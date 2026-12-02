import pytest

from conftest import QUEST_FIELDS, QUEST_ROWS, render_export
from levelpath_pipeline.questiedb_export import ExportFormatError, load_export_dir, parse_export


def test_parses_real_rows_by_header_names():
    table = parse_export(render_export("quest", QUEST_FIELDS, QUEST_ROWS))
    assert table.entity == "quest"
    assert table.authored_included is True
    q = table.rows[867]
    assert q["name"] == "Harpy Raiders"
    assert q["startedBy"] == [[3449]]
    assert q["requiredLevel"] == 12
    assert q["questLevel"] == 15
    assert q["requiredRaces"] == 8589934770
    assert q["objectives"] == [None, None, [[5064]]]
    assert q["zoneOrSort"] == 17
    assert q["nextQuestInChain"] == 875
    assert q["reputationReward"] == [[76, 250]]
    assert "requiredClasses" not in q  # nil fields are absent
    assert table.rows[2]["startedBy"] == [None, None, [16305]]


def test_detects_exports_without_authored_corrections():
    assert parse_export(render_export("quest", QUEST_FIELDS, QUEST_ROWS, authored=False)).authored_included is False


def test_rejects_a_field_index_the_header_does_not_name():
    text = render_export("quest", QUEST_FIELDS[:3], {1: '{"x",nil,nil,5}'})
    with pytest.raises(ExportFormatError, match="field index 4"):
        parse_export(text)


def test_rejects_truncated_files():
    text = render_export("quest", QUEST_FIELDS, QUEST_ROWS).replace("return quest", "")
    with pytest.raises(ExportFormatError, match="missing final"):
        parse_export(text)


def test_rejects_unrecognized_lines_with_a_line_number():
    text = render_export("quest", QUEST_FIELDS, QUEST_ROWS).replace("local quest = {}", "local quest = {}\nprint(1)")
    with pytest.raises(ExportFormatError, match=r":\d+: unrecognized line"):
        parse_export(text)


def test_rejects_rows_for_another_entity():
    text = render_export("quest", QUEST_FIELDS, {}).replace("return quest", 'npc[1]={"x"}\nreturn quest')
    with pytest.raises(ExportFormatError, match="outside"):
        parse_export(text)


def test_reports_bad_row_literals():
    text = render_export("quest", QUEST_FIELDS, {5: '{"broken",'})
    with pytest.raises(ExportFormatError, match="bad row literal for id 5"):
        parse_export(text)


def test_load_export_dir(questiedb):
    tables = load_export_dir(questiedb / "src/corrections/Forever/combined")
    assert set(tables) == {"quest", "npc", "object", "item"}
    assert tables["npc"].rows[3449]["friendlyToFaction"] == "H"


def test_load_export_dir_explains_a_missing_export(tmp_path):
    with pytest.raises(FileNotFoundError, match="export-forever.lua"):
        load_export_dir(tmp_path)
