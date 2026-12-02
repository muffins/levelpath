import pytest

from conftest import QUESTXP_CLASSIC
from levelpath_pipeline.questxp import load_questxp, parse_questxp


def test_parses_table_form_ignoring_comments():
    assert parse_questxp(QUESTXP_CLASSIC) == {2: (30, 2450), 867: (15, 1050), 9002: (26, 1650)}


def test_parses_assignment_form_and_negative_levels():
    assert parse_questxp("QuestXP.db[5] = {20, 390}\nQuestXP.db[6] = {-1, 0}") == {5: (20, 390), 6: (-1, 0)}


def test_later_files_override_earlier_ones(questiedb):
    xp = load_questxp(questiedb)
    assert xp[9002] == (26, 1750)  # traces override classic
    assert xp[9003] == (26, 1700)  # traces add new quests
    assert xp[867] == (15, 1050)


def test_missing_folder_is_an_error(tmp_path):
    with pytest.raises(FileNotFoundError):
        load_questxp(tmp_path)
