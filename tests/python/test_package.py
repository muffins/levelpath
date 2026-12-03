import zipfile

import pytest

import package


def make_repo(root, version="0.4.0", with_pack=True):
    addon = root / "addon" / "LevelPath"
    (addon / "Core").mkdir(parents=True)
    (addon / "LevelPath.toc").write_text(f"## Interface: 16001\n## Version: {version}\n\nCore\\Init.lua\n")
    (addon / "Core" / "Init.lua").write_text("-- init\n")
    (addon / "Core" / "junk.pyc").write_bytes(b"x")
    if with_pack:
        pack = root / "build" / "addon" / "LevelPath_Data_Horde"
        pack.mkdir(parents=True)
        (pack / "Meta.lua").write_text("-- meta\n")
    return root


def test_toc_version(tmp_path):
    repo = make_repo(tmp_path)
    assert package.toc_version(repo / "addon" / "LevelPath" / "LevelPath.toc") == "0.4.0"
    bad = tmp_path / "bad.toc"
    bad.write_text("## Interface: 16001\n")
    with pytest.raises(ValueError):
        package.toc_version(bad)


def test_zip_has_addon_folders_at_the_top_level(tmp_path):
    repo = make_repo(tmp_path / "repo")
    assert package.main(["--out", str(tmp_path / "dist")], repo_root=repo) == 0
    with zipfile.ZipFile(tmp_path / "dist" / "LevelPath-0.4.0.zip") as zf:
        names = sorted(zf.namelist())
    assert names == [
        "LevelPath/Core/Init.lua",
        "LevelPath/LevelPath.toc",
        "LevelPath_Data_Horde/Meta.lua",
    ]


def test_zip_is_reproducible(tmp_path):
    repo = make_repo(tmp_path / "repo")
    package.main(["--out", str(tmp_path / "a")], repo_root=repo)
    package.main(["--out", str(tmp_path / "b")], repo_root=repo)
    first = (tmp_path / "a" / "LevelPath-0.4.0.zip").read_bytes()
    assert first == (tmp_path / "b" / "LevelPath-0.4.0.zip").read_bytes()


def test_refuses_without_a_data_pack_unless_allowed(tmp_path, capsys):
    repo = make_repo(tmp_path / "repo", with_pack=False)
    assert package.main(["--out", str(tmp_path / "dist")], repo_root=repo) == 2
    assert "no data pack" in capsys.readouterr().err
    assert package.main(["--out", str(tmp_path / "dist"), "--allow-no-pack"], repo_root=repo) == 0
