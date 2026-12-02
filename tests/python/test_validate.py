from levelpath_pipeline.model import Dataset
from levelpath_pipeline.validate import ERROR, WARNING, errors, validate


def quest(qid, **overrides):
    q = {
        "id": qid, "startNpcs": [1], "endNpcs": [1], "endObjects": [], "killNpcs": [], "collectItems": [],
        "preQuestSingle": [], "preQuestGroup": [], "exclusiveTo": [],
    }
    q.update(overrides)
    return q


NPC = {1: {"id": 1, "spawns": {17: [[1, 1]]}}, 2: {"id": 2, "spawns": {}}}


def kinds(issues, severity=None):
    return sorted({i.kind for i in issues if severity is None or i.severity == severity})


def test_clean_data_has_no_issues():
    assert validate(Dataset(quests={1: quest(1), 2: quest(2, preQuestSingle=[1])}, npcs=NPC)) == []


def test_each_warning_kind_is_detected():
    data = Dataset(
        quests={
            1: quest(1, endNpcs=[]),  # no finisher
            2: quest(2, endNpcs=[99]),  # unknown NPC
            3: quest(3, startNpcs=[2]),  # NPC with no spawn
            4: quest(4, preQuestGroup=[404]),  # unknown prerequisite
            5: quest(5, killNpcs=[2]),  # kill target with no spawns
            6: quest(6, collectItems=[77]),  # item with no known source
        },
        npcs=NPC,
    )
    issues = validate(data)
    assert kinds(issues, WARNING) == ["item_no_source", "no_finisher", "npc_no_spawn", "objective_no_spawn",
                                      "unknown_npc", "unknown_quest"]
    assert errors(issues) == []


def test_prerequisite_cycles_are_errors_reported_once():
    data = Dataset(
        quests={
            10: quest(10, preQuestSingle=[12]),
            11: quest(11, preQuestGroup=[10]),
            12: quest(12, preQuestSingle=[11]),
            20: quest(20, preQuestSingle=[20]),  # self-cycle
            30: quest(30, preQuestSingle=[10]),  # depends on a cycle but is not in it
        },
        npcs=NPC,
    )
    errs = errors(validate(data))
    assert [e.kind for e in errs] == ["prereq_cycle", "prereq_cycle"]
    assert sorted(e.entity_id for e in errs) == [10, 20]
    assert all(e.severity == ERROR for e in errs)
    assert "->" in str(errs[0])


def test_errors_sort_before_warnings():
    data = Dataset(quests={1: quest(1, endNpcs=[], preQuestSingle=[1])}, npcs=NPC)
    issues = validate(data)
    assert issues[0].severity == ERROR
