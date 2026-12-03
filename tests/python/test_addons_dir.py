import pytest

from addons_dir import (
    ENV_VAR,
    AddonsDirError,
    default_addons_dir,
    existing_addons_dir,
    resolve_addons_dir,
)


def test_windows_default():
    assert default_addons_dir("win32") == r"C:\Program Files\Blizzard\World of Warcraft\_forever_\Interface\AddOns"


def test_linux_default_expands_home():
    assert default_addons_dir("linux", home="/home/me") == (
        "/home/me/.local/share/Steam/steamapps/compatdata/3356947353/pfx/drive_c/"
        "Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns"
    )


def test_no_default_on_other_platforms():
    assert default_addons_dir("darwin") is None
    with pytest.raises(AddonsDirError, match=ENV_VAR):
        resolve_addons_dir(None, environ={}, platform="darwin")


def test_flag_beats_environment_beats_default():
    env = {ENV_VAR: "/from/env/AddOns"}
    assert resolve_addons_dir("/from/flag/AddOns", environ=env, platform="linux") == ("/from/flag/AddOns", "flag")
    assert resolve_addons_dir(None, environ=env, platform="linux") == ("/from/env/AddOns", "env")
    path, source = resolve_addons_dir(None, environ={}, platform="linux", home="/h")
    assert source == "default"
    assert path.startswith("/h/.local/share/Steam")


def test_blank_environment_value_is_ignored():
    assert resolve_addons_dir(None, environ={ENV_VAR: "  "}, platform="win32")[1] == "default"


def test_existing_addons_dir_requires_the_folder(tmp_path):
    with pytest.raises(AddonsDirError, match="not found"):
        existing_addons_dir(str(tmp_path / "AddOns"), environ={})


def test_existing_addons_dir_requires_the_name_addons(tmp_path):
    other = tmp_path / "Documents"
    other.mkdir()
    with pytest.raises(AddonsDirError, match="must be named AddOns"):
        existing_addons_dir(str(other), environ={})
    addons = tmp_path / "AddOns"
    addons.mkdir()
    assert existing_addons_dir(str(addons), environ={}) == addons
