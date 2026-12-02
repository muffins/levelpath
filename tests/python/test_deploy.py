import pytest

import deploy


def make_repo(root):
    (root / "addon" / "LevelPath" / "Core").mkdir(parents=True)
    (root / "addon" / "LevelPath" / "LevelPath.toc").write_text("## Interface: 16001\n")
    (root / "addon" / "LevelPath" / "Core" / "Init.lua").write_text("-- init\n")
    (root / "addon" / "NotOurs").mkdir()
    (root / "build" / "addon" / "LevelPath_Data_Horde").mkdir(parents=True)
    (root / "build" / "addon" / "LevelPath_Data_Horde" / "Meta.lua").write_text("-- meta\n")
    return root


def test_find_sources_only_picks_levelpath_folders(tmp_path):
    repo = make_repo(tmp_path / "repo")
    assert [p.name for p in deploy.find_sources(repo)] == ["LevelPath", "LevelPath_Data_Horde"]


def test_find_sources_rejects_duplicates(tmp_path):
    repo = make_repo(tmp_path / "repo")
    (repo / "build" / "addon" / "LevelPath").mkdir()
    with pytest.raises(RuntimeError, match="both"):
        deploy.find_sources(repo)


def test_deploy_copies_and_replaces_without_touching_other_addons(tmp_path):
    repo = make_repo(tmp_path / "repo")
    addons = tmp_path / "AddOns"
    (addons / "Questie").mkdir(parents=True)
    (addons / "Questie" / "keep.lua").write_text("x")
    (addons / "LevelPath").mkdir()
    (addons / "LevelPath" / "stale.lua").write_text("old")

    deploy.deploy(deploy.find_sources(repo), addons, log=lambda _: None)

    assert (addons / "LevelPath" / "Core" / "Init.lua").read_text() == "-- init\n"
    assert not (addons / "LevelPath" / "stale.lua").exists()
    assert (addons / "LevelPath_Data_Horde" / "Meta.lua").exists()
    assert (addons / "Questie" / "keep.lua").read_text() == "x"
    assert not any(p.name.startswith(".") for p in addons.iterdir())


def test_dry_run_writes_nothing(tmp_path):
    repo = make_repo(tmp_path / "repo")
    addons = tmp_path / "AddOns"
    addons.mkdir()
    lines = []
    deploy.deploy(deploy.find_sources(repo), addons, dry_run=True, log=lines.append)
    assert list(addons.iterdir()) == []
    assert all(line.startswith("[dry run] create") for line in lines)


def test_refuses_non_levelpath_sources(tmp_path):
    other = tmp_path / "Questie"
    other.mkdir()
    with pytest.raises(ValueError):
        deploy.deploy([other], tmp_path, log=lambda _: None)


def test_main_reports_a_missing_addons_folder(tmp_path, capsys):
    assert deploy.main(["--addons-dir", str(tmp_path / "missing" / "AddOns")]) == 2
    assert "not found" in capsys.readouterr().err
