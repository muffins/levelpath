"""Read QuestieDB's quest XP support data: support/Forever/QuestXP/*.lua.

Two formats occur, and later files override earlier ones for the same quest:
    QuestXP.db = {
      [2] = {30, 2450}, -- comment
    }
    QuestXP.db[2] = {30, 2450}
Each value is {questLevel, fullXp}.
"""

from __future__ import annotations

import re
from pathlib import Path

_ENTRY = re.compile(r"\[\s*(\d+)\s*\]\s*=\s*\{\s*(-?\d+)\s*,\s*(-?\d+)\s*\}")

# Load order used by QuestieDB for Forever: classic base first, then trace-derived additions.
QUESTXP_FILES = ("xpDB-classic.lua", "xpDB-traces.lua")
QUESTXP_SUBDIR = Path("support/Forever/QuestXP")


def parse_questxp(text: str) -> dict[int, tuple[int, int]]:
    result: dict[int, tuple[int, int]] = {}
    for line in text.splitlines():
        code = line.split("--", 1)[0]
        for m in _ENTRY.finditer(code):
            result[int(m.group(1))] = (int(m.group(2)), int(m.group(3)))
    return result


def load_questxp(questiedb_root: Path) -> dict[int, tuple[int, int]]:
    merged: dict[int, tuple[int, int]] = {}
    folder = Path(questiedb_root) / QUESTXP_SUBDIR
    found = False
    for name in QUESTXP_FILES:
        path = folder / name
        if path.is_file():
            found = True
            merged.update(parse_questxp(path.read_text(encoding="utf-8")))
    if not found:
        raise FileNotFoundError(f"No quest XP files found in {folder}")
    return merged
