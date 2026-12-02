"""Read QuestieDB's Forever zone support data (support/Forever/Zones).

* areaIdToUiMapId.lua: AreaTable zone ID -> UiMap ID (what C_Map uses in game), with the zone name
  in a trailing comment. Two blocks: an override (wins) and the main table.
* subZoneToParentZone.lua: sub-area -> parent zone. Same two-block layout.
* dungeons.lua: instance area IDs (with alternative IDs), so quests inside instances can be excluded.
"""

from __future__ import annotations

import re
from dataclasses import dataclass, field
from pathlib import Path

ZONES_SUBDIR = Path("support/Forever/Zones")

_BLOCK = re.compile(r"^ZoneDB\.private\.(\w+)\s*=\s*\[\[return \{\s*$(.*?)^\}\]\]", re.M | re.S)
_PAIR = re.compile(r"^\s*\[(\d+)\]\s*=\s*(\d+)\s*,?\s*(?:--\s*(.*?))?\s*$")
_DUNGEON = re.compile(r'^\s*\[(\d+)\]\s*=\s*\{"((?:[^"\\]|\\.)*)"\s*,\s*(\{[^}]*\}|nil)')


@dataclass
class ZoneData:
    ui_map: dict[int, int] = field(default_factory=dict)  # areaId -> uiMapId
    names: dict[int, str] = field(default_factory=dict)  # areaId -> name
    parents: dict[int, int] = field(default_factory=dict)  # subAreaId -> parentAreaId
    instances: dict[int, str] = field(default_factory=dict)  # instance areaId -> name

    def parent(self, area_id: int) -> int:
        """Follow sub-zone links to the top-level zone (cycle-safe)."""
        seen = set()
        while area_id in self.parents and area_id not in seen:
            seen.add(area_id)
            nxt = self.parents[area_id]
            if nxt == area_id or nxt == 0:
                break
            area_id = nxt
        return area_id

    def is_instance(self, area_id: int) -> bool:
        return area_id in self.instances or self.parent(area_id) in self.instances


def parse_blocks(text: str) -> dict[str, list[tuple[int, int, str | None]]]:
    """Every `ZoneDB.private.<name> = [[return { ... }]]` block as (key, value, comment) rows."""
    blocks = {}
    for m in _BLOCK.finditer(text):
        rows = []
        for line in m.group(2).splitlines():
            pm = _PAIR.match(line)
            if pm:
                rows.append((int(pm.group(1)), int(pm.group(2)), pm.group(3) or None))
        blocks[m.group(1)] = rows
    return blocks


def _merged(blocks, main: str, override: str):
    if main not in blocks:
        raise ValueError(f"zone data block {main!r} not found")
    merged = {k: (v, c) for k, v, c in blocks[main]}
    merged.update({k: (v, c) for k, v, c in blocks.get(override, [])})
    return merged


def parse_area_to_uimap(text: str) -> tuple[dict[int, int], dict[int, str]]:
    blocks = parse_blocks(text)
    merged = _merged(blocks, "areaIdToUiMapId", "areaIdToUiMapIdOverride")
    main_names = {k: c for k, _, c in blocks["areaIdToUiMapId"] if c}
    ui_map = {k: v for k, (v, _) in merged.items() if v != 0}
    names = {}
    for k, (_, comment) in merged.items():
        name = main_names.get(k) or comment
        if name and k in ui_map:  # override-only rows carry notes, not names
            names[k] = name
    return ui_map, names


def parse_subzones(text: str) -> dict[int, int]:
    merged = _merged(parse_blocks(text), "subZoneToParentZone", "subZoneToParentZoneOverride")
    return {k: v for k, (v, _) in merged.items()}


def parse_dungeons(text: str) -> dict[int, str]:
    instances = {}
    for line in text.splitlines():
        m = _DUNGEON.match(line)
        if m:
            area_id, name, alts = int(m.group(1)), m.group(2), m.group(3)
            instances[area_id] = name
            if alts != "nil":
                for alt in re.findall(r"\d+", alts):
                    instances.setdefault(int(alt), name)
    return instances


def load_zones(questiedb_root: Path) -> ZoneData:
    folder = Path(questiedb_root) / ZONES_SUBDIR
    ui_map, names = parse_area_to_uimap((folder / "areaIdToUiMapId.lua").read_text(encoding="utf-8"))
    parents = parse_subzones((folder / "subZoneToParentZone.lua").read_text(encoding="utf-8"))
    instances = parse_dungeons((folder / "dungeons.lua").read_text(encoding="utf-8"))
    return ZoneData(ui_map=ui_map, names=names, parents=parents, instances=instances)
