"""Install the development toolchain into the repository (Windows or Linux).

Creates:
  .venv/          Python virtual environment with hererocks, pytest, ruff and the pipeline (editable)
  .tools/lua51/   Lua 5.1 (the version WoW uses) with LuaRocks, busted and luacheck

Usage:
    python tools/bootstrap.py

Building Lua needs a C compiler: gcc and make on Linux; on Windows, the Visual Studio Build Tools
("Desktop development with C++") or MinGW on PATH. hererocks finds them automatically.
"""

from __future__ import annotations

import os
import subprocess
import sys
import venv
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
IS_WINDOWS = os.name == "nt"
VENV = REPO_ROOT / ".venv"
VENV_BIN = VENV / ("Scripts" if IS_WINDOWS else "bin")
LUA_DIR = REPO_ROOT / ".tools" / "lua51"
LUA_ROCKS = ("busted", "luacheck")


def run(cmd: list[str]) -> None:
    print("+", " ".join(cmd), flush=True)
    subprocess.check_call(cmd, cwd=REPO_ROOT)


def main() -> int:
    if not VENV.exists():
        print(f"Creating {VENV}")
        venv.create(VENV, with_pip=True)
    python = str(VENV_BIN / ("python.exe" if IS_WINDOWS else "python"))
    run([python, "-m", "pip", "install", "--upgrade", "pip"])
    run([python, "-m", "pip", "install", "-r", "requirements-dev.txt"])
    run([python, "-m", "pip", "install", "-e", "."])  # makes `python -m levelpath_pipeline` work

    luarocks = LUA_DIR / "bin" / ("luarocks.bat" if IS_WINDOWS else "luarocks")
    if not luarocks.exists():
        cmd = [python, "-m", "hererocks", str(LUA_DIR), "-l", "5.1", "-r", "latest"]
        if not IS_WINDOWS:
            cmd.append("--no-readline")  # not needed, and avoids requiring readline headers
        run(cmd)
    for rock in LUA_ROCKS:
        run([str(luarocks), "install", rock])

    print("\nToolchain ready. Run: python tools/test.py")
    return 0


if __name__ == "__main__":
    sys.exit(main())
