import argparse
import subprocess

import pytest

from conftest import QUEST_ROWS, make_questiedb
from levelpath_pipeline import build
from levelpath_pipeline.build import main, parse_levels, unpinned_reason


def test_parse_levels():
    assert parse_levels("20-40") == (20, 40)
    assert parse_levels(None) is None
    for bad in ("40-20", "x", "0-10", "20"):
        with pytest.raises(argparse.ArgumentTypeError):
            parse_levels(bad)


def test_end_to_end_build(questiedb, tmp_path, capsys):
    out = tmp_path / "out"
    assert main(["build", "--questiedb", str(questiedb), "--levels", "20-30", "--out", str(out)]) == 0
    pack = out / "LevelPath_Data_Horde"
    assert (pack / "LevelPath_Data_Horde.toc").exists()
    meta = (pack / "Meta.lua").read_text()
    for count in ("quests=5", "zones=3", "items=1"):
        assert count in meta, count
    assert "authoredCorrections=true" in meta
    assert "wrote" in capsys.readouterr().out


def test_build_refuses_to_write_a_pack_with_errors(tmp_path, capsys):
    rows = dict(QUEST_ROWS)
    rows[9005] = '{"Loop A",{{9101}},{{9101}},24,26,0,nil,nil,nil,nil,nil,nil,{9006}}'
    rows[9006] = '{"Loop B",{{9101}},{{9101}},24,26,0,nil,nil,nil,nil,nil,nil,{9005}}'
    qdb = make_questiedb(tmp_path / "QuestieDB", quest_rows=rows)
    out = tmp_path / "out"
    assert main(["build", "--questiedb", str(qdb), "--out", str(out)]) == 1
    assert "prereq_cycle" in capsys.readouterr().err
    assert not out.exists()


def fake_git(head, changed=""):
    calls = []

    def runner(cmd, **kwargs):
        calls.append(cmd)
        out = head if "rev-parse" in cmd else changed
        return subprocess.CompletedProcess(cmd, 0, stdout=out + "\n", stderr="")

    return runner, calls


def test_unpinned_reason_accepts_only_the_pinned_clean_commit(tmp_path):
    runner, _ = fake_git("abc")
    assert unpinned_reason(tmp_path, "abc", runner) is None
    assert "pins def" in unpinned_reason(tmp_path, "def", runner)
    dirty, _ = fake_git("abc", " M tools/export-forever.lua")
    assert "local changes" in unpinned_reason(tmp_path, "abc", dirty)
    assert "missing" in unpinned_reason(tmp_path, None, runner)

    def broken(cmd, **kwargs):
        raise subprocess.CalledProcessError(128, cmd)

    assert "not a git checkout" in unpinned_reason(tmp_path, "abc", broken)


def test_run_export_refuses_an_unpinned_checkout(questiedb, tmp_path, monkeypatch, capsys):
    ran = []
    monkeypatch.setattr(build, "run_export", lambda *a: ran.append(a))
    monkeypatch.setattr(build, "unpinned_reason", lambda *a: "QuestieDB is at x, but questiedb.ref pins y")
    args = ["build", "--questiedb", str(questiedb), "--out", str(tmp_path / "out"), "--run-export"]
    assert main(args) == 2
    assert "refusing to run" in capsys.readouterr().err
    assert ran == []
    assert main([*args, "--allow-unpinned"]) == 0
    assert len(ran) == 1
    assert "unpinned" in capsys.readouterr().err


def test_build_warns_when_authored_corrections_are_missing(tmp_path, capsys):
    qdb = make_questiedb(tmp_path / "QuestieDB", authored=False)
    assert main(["build", "--questiedb", str(qdb), "--out", str(tmp_path / "out")]) == 0
    assert "--include-authored" in capsys.readouterr().err
