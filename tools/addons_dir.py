"""Find the WoW Forever AddOns folder. Shared by deploy.py and the data pipeline.

Lookup order, first match wins:
  1. an explicit value (the --addons-dir command-line flag)
  2. the LEVELPATH_ADDONS_DIR environment variable
  3. the default for this operating system
"""

from __future__ import annotations

import os
import sys
from collections.abc import Mapping
from pathlib import Path, PurePosixPath, PureWindowsPath

ENV_VAR = "LEVELPATH_ADDONS_DIR"

WINDOWS_DEFAULT = r"C:\Program Files\Blizzard\World of Warcraft\_forever_\Interface\AddOns"
# Steam (Proton) prefix for the WoW Forever install on Linux.
LINUX_DEFAULT = (
    "~/.local/share/Steam/steamapps/compatdata/3356947353/pfx/drive_c/"
    "Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns"
)


class AddonsDirError(RuntimeError):
    """The AddOns folder could not be determined or does not exist."""


def default_addons_dir(platform: str | None = None, home: str | None = None) -> str | None:
    """The default AddOns folder for a platform, as a string, or None if there is no default."""
    platform = platform or sys.platform
    if platform.startswith("win"):
        return str(PureWindowsPath(WINDOWS_DEFAULT))
    if platform.startswith("linux"):
        home = home if home is not None else str(Path.home())
        return str(PurePosixPath(LINUX_DEFAULT.replace("~", home, 1)))
    return None


def resolve_addons_dir(
    explicit: str | None = None,
    environ: Mapping[str, str] | None = None,
    platform: str | None = None,
    home: str | None = None,
) -> tuple[str, str]:
    """Return (path, source), where source is "flag", "env" or "default". Does not check existence."""
    environ = os.environ if environ is None else environ
    if explicit:
        return os.path.expanduser(explicit), "flag"
    env_value = environ.get(ENV_VAR, "").strip()
    if env_value:
        return os.path.expanduser(env_value), "env"
    default = default_addons_dir(platform, home)
    if default is None:
        raise AddonsDirError(
            f"No default AddOns folder for platform {platform or sys.platform!r}; "
            f"pass --addons-dir or set {ENV_VAR}."
        )
    return default, "default"


def existing_addons_dir(explicit: str | None = None, **kwargs) -> Path:
    """Resolve the AddOns folder and require that it exists and is named AddOns."""
    path_str, source = resolve_addons_dir(explicit, **kwargs)
    path = Path(path_str)
    if not path.is_dir():
        raise AddonsDirError(
            f"AddOns folder not found: {path} (from {source}). "
            f"Pass --addons-dir or set {ENV_VAR}."
        )
    if path.name.lower() != "addons":
        raise AddonsDirError(f"Refusing to use {path}: the folder must be named AddOns.")
    return path
