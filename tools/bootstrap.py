"""Install the development toolchain into the repository (Windows or Linux).

Creates:
  .venv/          Python virtual environment with hererocks, pytest, ruff and the pipeline (editable)
  .tools/lua51/   Lua 5.1 (the version WoW uses) with LuaRocks, busted and luacheck

Usage:
    python tools/bootstrap.py

Building Lua needs a C compiler: gcc and make on Linux. On Windows it uses MSVC (Visual Studio or the
Build Tools with "Desktop development with C++"): if `cl` is not already on PATH, the newest install
with the C++ tools is found with vswhere and its x64 environment is loaded automatically, so no
Developer Command Prompt is needed. MSVC is always preferred over any MinGW gcc that happens to be on
PATH (for example Strawberry Perl's), so local builds match CI.
"""

from __future__ import annotations

import os
import shutil
import subprocess
import sys
import venv
from collections.abc import Callable, Mapping
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
IS_WINDOWS = os.name == "nt"
VENV = REPO_ROOT / ".venv"
VENV_BIN = VENV / ("Scripts" if IS_WINDOWS else "bin")
LUA_DIR = REPO_ROOT / ".tools" / "lua51"
LUA_ROCKS = ("busted", "luacheck")

VSWHERE = Path(os.environ.get("PROGRAMFILES(X86)", r"C:\Program Files (x86)")) / (
    r"Microsoft Visual Studio\Installer\vswhere.exe"
)
VC_TOOLS_COMPONENT = "Microsoft.VisualStudio.Component.VC.Tools.x86.x64"
# Windows hardening that stops programs being run from the current folder. hererocks starts
# LuaRocks' install.bat by name from inside the unpacked LuaRocks folder, which this blocks.
NO_CWD_EXE_VAR = "NoDefaultCurrentDirectoryInExePath"


def run(cmd: list[str], env: Mapping[str, str] | None = None) -> None:
    print("+", " ".join(cmd), flush=True)
    subprocess.check_call(cmd, cwd=REPO_ROOT, env=dict(env) if env is not None else None)


def parse_set_output(text: str) -> dict[str, str]:
    """Environment variables from the output of cmd's `set` (NAME=value per line)."""
    env = {}
    for line in text.splitlines():
        name, sep, value = line.partition("=")
        if sep and name and not name.startswith("="):  # cmd lists per-drive "=C:" entries; skip them
            env[name] = value
    return env


def find_vcvars(vswhere: Path = VSWHERE, runner: Callable[..., str] = subprocess.check_output) -> Path | None:
    """vcvars64.bat of the newest Visual Studio install that has the x64 C++ tools, or None."""
    if not vswhere.is_file():
        return None
    try:
        out = runner([str(vswhere), "-latest", "-products", "*", "-requires", VC_TOOLS_COMPONENT,
                      "-property", "installationPath"], text=True)
    except (OSError, subprocess.CalledProcessError):
        return None
    for line in out.splitlines():
        candidate = Path(line.strip()) / "VC" / "Auxiliary" / "Build" / "vcvars64.bat"
        if line.strip() and candidate.is_file():
            return candidate
    return None


def msvc_env() -> dict[str, str] | None:
    """The environment to build with MSVC, or None when MSVC is not available."""
    if shutil.which("cl"):
        return dict(os.environ)  # already in a Developer prompt (or CI's msvc-dev-cmd)
    vcvars = find_vcvars()
    if not vcvars:
        return None
    print(f"Loading the MSVC environment from {vcvars}", flush=True)
    out = subprocess.check_output(f'cmd /d /s /c ""{vcvars}" >nul && set"', text=True, shell=False)
    return parse_set_output(out)


def main() -> int:
    if not VENV.exists():
        print(f"Creating {VENV}")
        venv.create(VENV, with_pip=True)
    python = str(VENV_BIN / ("python.exe" if IS_WINDOWS else "python"))
    run([python, "-m", "pip", "install", "--upgrade", "pip"])
    run([python, "-m", "pip", "install", "-r", "requirements-dev.txt"])
    run([python, "-m", "pip", "install", "-e", "."])  # makes `python -m levelpath_pipeline` work

    luarocks = LUA_DIR / "bin" / ("luarocks.bat" if IS_WINDOWS else "luarocks")
    env = None
    if IS_WINDOWS:
        # Needed both to build Lua and for the C modules busted depends on (luafilesystem, luasystem, ...).
        env = msvc_env()
        if env is None:
            print("error: no MSVC found. Install Visual Studio or the Build Tools with "
                  "'Desktop development with C++'.", file=sys.stderr)
            return 2
    if not luarocks.exists():
        cmd = [python, "-m", "hererocks", str(LUA_DIR), "-l", "5.1", "-r", "latest"]
        if IS_WINDOWS:
            if os.environ.get(NO_CWD_EXE_VAR):
                print(f"error: {NO_CWD_EXE_VAR} is set in this shell. hererocks needs to run LuaRocks' "
                      "install.bat from its own folder, which that setting blocks. Run the bootstrap from a "
                      "terminal without it (it is not a default Windows setting; some tools set it for "
                      "their own child processes).", file=sys.stderr)
                return 2
            cmd += ["--target", "vs"]
        else:
            cmd.append("--no-readline")  # not needed, and avoids requiring readline headers
        run(cmd, env)
    for rock in LUA_ROCKS:
        run([str(luarocks), "install", rock], env)

    print("\nToolchain ready. Run: python tools/test.py")
    return 0


if __name__ == "__main__":
    sys.exit(main())
