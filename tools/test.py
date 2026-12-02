"""Run every check: luacheck, busted, ruff and pytest. Works on Windows and Linux.

Usage:
    python tools/test.py              # everything
    python tools/test.py --only lua   # luacheck + busted
    python tools/test.py --only python
    python tools/test.py --watch      # rerun whenever a file changes

Run `python tools/bootstrap.py` once first to install the toolchain into .tools/ and .venv/.
"""

from __future__ import annotations

import argparse
import os
import subprocess
import sys
import time
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
IS_WINDOWS = os.name == "nt"
LUA_BIN = REPO_ROOT / ".tools" / "lua51" / "bin"
VENV_BIN = REPO_ROOT / ".venv" / ("Scripts" if IS_WINDOWS else "bin")
WATCH_DIRS = ("addon", "pipeline", "tests", "tools")


def tool(directory: Path, name: str) -> str:
    """Path to a toolchain executable, preferring the repo-local one."""
    candidates = [name + ext for ext in ((".bat", ".exe", ".cmd", "") if IS_WINDOWS else ("",))]
    for candidate in candidates:
        path = directory / candidate
        if path.exists():
            return str(path)
    return name  # fall back to PATH


def python_exe() -> str:
    exe = VENV_BIN / ("python.exe" if IS_WINDOWS else "python")
    return str(exe) if exe.exists() else sys.executable


def steps(only: str | None) -> list[tuple[str, list[str]]]:
    lua = [
        ("luacheck", [tool(LUA_BIN, "luacheck"), "addon", "tests/lua"]),
        ("busted", [tool(LUA_BIN, "busted")]),
    ]
    py = [
        ("ruff", [python_exe(), "-m", "ruff", "check", "pipeline", "tools", "tests/python"]),
        ("pytest", [python_exe(), "-m", "pytest"]),
    ]
    if only == "lua":
        return lua
    if only == "python":
        return py
    return lua + py


def run_all(only: str | None) -> bool:
    results = []
    for name, cmd in steps(only):
        print(f"\n=== {name} ===", flush=True)
        try:
            code = subprocess.call(cmd, cwd=REPO_ROOT)
        except FileNotFoundError:
            print(f"{name}: not found ({cmd[0]}). Run: python tools/bootstrap.py")
            code = 127
        results.append((name, code))
    print("\n=== summary ===")
    for name, code in results:
        print(f"{'PASS' if code == 0 else 'FAIL'}  {name}")
    return all(code == 0 for _, code in results)


def snapshot() -> dict[str, float]:
    mtimes = {}
    for directory in WATCH_DIRS:
        for path in (REPO_ROOT / directory).rglob("*"):
            if path.is_file() and path.suffix in {".lua", ".py", ".toc"} and "__pycache__" not in path.parts:
                mtimes[str(path)] = path.stat().st_mtime
    return mtimes


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--only", choices=["lua", "python"])
    parser.add_argument("--watch", action="store_true")
    args = parser.parse_args(argv)

    ok = run_all(args.only)
    if not args.watch:
        return 0 if ok else 1
    last = snapshot()
    print("\nWatching for changes (Ctrl+C to stop)...")
    try:
        while True:
            time.sleep(1)
            current = snapshot()
            if current != last:
                last = current
                run_all(args.only)
    except KeyboardInterrupt:
        return 0


if __name__ == "__main__":
    sys.exit(main())
