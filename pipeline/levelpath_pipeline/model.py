"""Normalize QuestieDB rows into the compact shapes the addon uses, and select one faction's data.

Field names on the output are the addon's (camelCase, matching Planner/Eligibility.lua), so the
emitted Lua needs no translation layer.
"""

from __future__ import annotations

from collections.abc import Iterable, Mapping
from dataclasses import dataclass, field

# Race ID -> bit index in quest race masks. Mirrors addon/LevelPath/Profiles/Race/Races.lua
# (source: QuestieDB src/corrections/enum/expansions.lua raceMaskById, Forever flavor).
RACE_BITS = {1: 0, 2: 1, 3: 2, 4: 3, 5: 4, 6: 5, 7: 6, 8: 7, 95: 32, 96: 33}
FACTION_RACES = {
    "Alliance": (1, 3, 4, 7, 95),
    "Horde": (2, 5, 6, 8, 96),
}
FACTION_TOKENS = {"Alliance": "A", "Horde": "H"}


def faction_mask(faction: str) -> int:
    return sum(1 << RACE_BITS[r] for r in FACTION_RACES[faction])


def as_mapping(value) -> dict:
    """QuestieDB tables come back as lists (dense) or dicts (sparse); give a 1-based dict either way."""
    if value is None:
        return {}
    if isinstance(value, list):
        return {i + 1: v for i, v in enumerate(value) if v is not None}
    if isinstance(value, dict):
        return value
    raise TypeError(f"expected a table, got {type(value).__name__}")


def id_list(value) -> list[int]:
    """A list of integer IDs from a Lua array (or nothing)."""
    if not value:
        return []
    items = value if isinstance(value, list) else [as_mapping(value)[k] for k in sorted(as_mapping(value))]
    return [int(v) for v in items if v is not None]


def _group(value, index: int):
    return as_mapping(value).get(index)


def _objective_ids(group) -> list[int]:
    """IDs from an objective group: [{id, text?, icon?}, ...]."""
    ids = []
    for entry in as_mapping(group).values():
        first = as_mapping(entry).get(1) if isinstance(entry, (list, dict)) else entry
        if isinstance(first, int):
            ids.append(first)
    return ids


def _kill_credit_ids(group) -> list[int]:
    """Kill-credit objectives: [{{npcIds...}, baseNpcId, text?, index}, ...] -> every NPC that counts."""
    ids: list[int] = []
    for entry in as_mapping(group).values():
        entry_map = as_mapping(entry)
        ids.extend(id_list(entry_map.get(1)))
        base = entry_map.get(2)
        if isinstance(base, int) and base > 0:
            ids.append(base)
    return sorted(set(ids))


def _pair(value):
    pair = id_list(value)
    if len(pair) == 2 and pair != [0, 0]:
        return pair
    return None


def normalize_quest(quest_id: int, row: Mapping, xp: tuple[int, int] | None) -> dict:
    started, finished, objectives = row.get("startedBy"), row.get("finishedBy"), row.get("objectives")
    out = {
        "id": quest_id,
        "name": row.get("name"),
        "requiredLevel": row.get("requiredLevel", 0),
        "questLevel": row.get("questLevel", 0),
        "requiredRaces": row.get("requiredRaces", 0),
        "requiredClasses": row.get("requiredClasses", 0),
        "requiredMaxLevel": row.get("requiredMaxLevel", 0),
        "startNpcs": id_list(_group(started, 1)),
        "startObjects": id_list(_group(started, 2)),
        "startItems": id_list(_group(started, 3)),
        "endNpcs": id_list(_group(finished, 1)),
        "endObjects": id_list(_group(finished, 2)),
        "killNpcs": _objective_ids(_group(objectives, 1)),
        "useObjects": _objective_ids(_group(objectives, 2)),
        "collectItems": _objective_ids(_group(objectives, 3)),
        "killCreditNpcs": _kill_credit_ids(_group(objectives, 5)),
        "preQuestSingle": id_list(row.get("preQuestSingle")),
        "preQuestGroup": id_list(row.get("preQuestGroup")),
        "exclusiveTo": id_list(row.get("exclusiveTo")),
        "nextQuestInChain": row.get("nextQuestInChain", 0),
        "parentQuest": row.get("parentQuest", 0),
        "breadcrumbForQuestId": row.get("breadcrumbForQuestId", 0),
        "zoneOrSort": row.get("zoneOrSort", 0),
        "specialFlags": row.get("specialFlags", 0),
        "requiredSkill": _pair(row.get("requiredSkill")),
        "requiredMinRep": _pair(row.get("requiredMinRep")),
        "baseXp": xp[1] if xp and xp[0] > 0 and xp[1] > 0 else 0,
        "xpLevel": xp[0] if xp and xp[0] > 0 else 0,
    }
    return out


def normalize_npc(npc_id: int, row: Mapping) -> dict:
    return {
        "id": npc_id,
        "name": row.get("name"),
        "minLevel": row.get("minLevel", 0),
        "maxLevel": row.get("maxLevel", 0),
        "rank": row.get("rank", 0),
        "zoneId": row.get("zoneID", 0),
        "friendlyTo": row.get("friendlyToFaction"),
        "spawns": normalize_spawns(row.get("spawns")),
    }


def normalize_object(object_id: int, row: Mapping) -> dict:
    return {
        "id": object_id,
        "name": row.get("name"),
        "zoneId": row.get("zoneID", 0),
        "spawns": normalize_spawns(row.get("spawns")),
    }


def normalize_item(item_id: int, row: Mapping) -> dict:
    return {
        "id": item_id,
        "name": row.get("name"),
        "npcDrops": id_list(row.get("npcDrops")),
        "objectDrops": id_list(row.get("objectDrops")),
        "itemDrops": id_list(row.get("itemDrops")),
    }


def normalize_spawns(value) -> dict[int, list[list[float]]]:
    """{zoneId: [[x, y], ...]} with the optional phase element dropped."""
    spawns: dict[int, list[list[float]]] = {}
    for zone_id, points in as_mapping(value).items():
        coords = []
        for point in as_mapping(points).values():
            p = as_mapping(point)
            x, y = p.get(1), p.get(2)
            if isinstance(x, (int, float)) and isinstance(y, (int, float)) and (x, y) != (-1, -1):
                coords.append([x, y])
        if coords:
            spawns[int(zone_id)] = coords
    return spawns


@dataclass
class Dataset:
    quests: dict[int, dict] = field(default_factory=dict)
    npcs: dict[int, dict] = field(default_factory=dict)
    objects: dict[int, dict] = field(default_factory=dict)
    zones: dict[int, dict] = field(default_factory=dict)
    items: dict[int, dict] = field(default_factory=dict)


# Most quest items drop from a handful of mobs; a few common ones drop from hundreds. Keep the route
# readable and the pack small by keeping at most this many sources per quest.
MAX_ITEM_SOURCES = 25


def spawn_center(spawns: dict[int, list[list[float]]], parent=lambda z: z) -> dict | None:
    """Centroid of the zone with the most spawn points, as {zone, x, y} (zone mapped to its parent).

    Points are in that zone's map percent, so the centroid is only taken within one zone.
    """
    if not spawns:
        return None
    zone, points = max(spawns.items(), key=lambda item: (len(item[1]), -item[0]))
    x = sum(p[0] for p in points) / len(points)
    y = sum(p[1] for p in points) / len(points)
    return {"zone": parent(zone), "x": round(x, 2), "y": round(y, 2)}


def _items_with_containers(data: Dataset, item_ids: list[int]) -> set[int]:
    """The items themselves plus any container items they come out of (one level deep)."""
    found = set(item_ids)
    for item in item_ids:
        found.update(data.items.get(item, {}).get("itemDrops", []))
    return found


def _item_sources(data: Dataset, quest: dict, field_name: str, table: dict) -> list[int]:
    """Where a quest's items come from (directly or via a container), preferring the quest's own zone."""
    items = _items_with_containers(data, quest["collectItems"])
    ids = sorted({src for item in items for src in data.items.get(item, {}).get(field_name, [])})
    located = [i for i in ids if table.get(i, {}).get("center")]
    local = [i for i in located if table[i]["center"]["zone"] == quest.get("zoneId")]
    return (local or located)[:MAX_ITEM_SOURCES]


def annotate(data: Dataset, zones) -> Dataset:
    """Add spawn centers, each quest's zone, and the zones table. `zones` is a zones.ZoneData.

    A quest's zone is its zoneOrSort when that is a zone (> 0); class and profession quests use a
    negative sort instead, so those fall back to where the quest giver stands.
    """
    for entity in list(data.npcs.values()) + list(data.objects.values()):
        entity["center"] = spawn_center(entity["spawns"], zones.parent)

    def center_zone(kind: str, ids: list[int]) -> int:
        table = data.npcs if kind == "npc" else data.objects
        for i in ids:
            center = table.get(i, {}).get("center")
            if center:
                return center["zone"]
        return 0

    for quest in data.quests.values():
        sort = quest.get("zoneOrSort") or 0
        zone = zones.parent(sort) if sort > 0 else 0
        zone = (zone or center_zone("npc", quest["startNpcs"]) or center_zone("object", quest["startObjects"])
                or center_zone("npc", quest["endNpcs"]))
        quest["zoneId"] = zone
        quest["inInstance"] = bool(sort > 0 and zones.is_instance(sort)) or bool(zone and zones.is_instance(zone))

    for quest in data.quests.values():
        quest["itemNpcs"] = _item_sources(data, quest, "npcDrops", data.npcs)
        quest["itemObjects"] = _item_sources(data, quest, "objectDrops", data.objects)

    used = {q["zoneId"] for q in data.quests.values() if q["zoneId"]}
    for entity in list(data.npcs.values()) + list(data.objects.values()):
        if entity.get("center"):
            used.add(entity["center"]["zone"])
    data.zones = {
        z: {"id": z, "uiMapId": zones.ui_map.get(z, 0), "name": zone_name(zones, z), "instance": zones.is_instance(z)}
        for z in sorted(used)
    }
    return data


def zone_name(zones, area_id: int) -> str | None:
    """A zone's display name. QuestieDB's area->UiMap comments label dungeons "Referenced dungeon area"
    and some sub-zones "Sub-zone -> Zone", so dungeons take their name from dungeons.lua and the
    arrow form keeps the part before the arrow."""
    name = zones.names.get(area_id)
    if name and " -> " in name:
        name = name.split(" -> ", 1)[0].strip()
    if zones.is_instance(area_id) and (not name or name.startswith("Referenced dungeon area")):
        name = zones.instances.get(area_id) or zones.instances.get(zones.parent(area_id)) or name
    return name or None


def build_dataset(tables: Mapping, questxp: Mapping[int, tuple[int, int]]) -> Dataset:
    """Normalize every row of the loaded export tables (EntityTable objects or row dicts)."""

    def rows(name):
        table = tables.get(name)
        if table is None:
            return {}
        return table.rows if hasattr(table, "rows") else table

    return Dataset(
        quests={qid: normalize_quest(qid, row, questxp.get(qid)) for qid, row in rows("quest").items()},
        npcs={nid: normalize_npc(nid, row) for nid, row in rows("npc").items()},
        objects={oid: normalize_object(oid, row) for oid, row in rows("object").items()},
        items={iid: normalize_item(iid, row) for iid, row in rows("item").items()},
    )


def quest_available_to_faction(quest: Mapping, faction: str) -> bool:
    races = quest.get("requiredRaces") or 0
    return races == 0 or (races & faction_mask(faction)) != 0


def select_pack(
    data: Dataset,
    faction: str,
    level_range: tuple[int, int] | None = None,
    extra_quests: Iterable[int] = (),
) -> Dataset:
    """One faction's quests (optionally limited by quest level) plus the NPCs/objects they reference.

    Quests with an unknown level (0 or negative) are kept, because they cannot be placed in a range.
    """
    lo, hi = level_range or (0, 10**6)
    extra = set(extra_quests)
    quests = {}
    for qid, quest in data.quests.items():
        if not quest_available_to_faction(quest, faction):
            continue
        level = quest.get("questLevel") or 0
        if qid in extra or level <= 0 or lo <= level <= hi:
            quests[qid] = quest

    npc_ids: set[int] = set()
    object_ids: set[int] = set()
    for quest in quests.values():
        npc_ids.update(quest["startNpcs"], quest["endNpcs"], quest["killNpcs"], quest["killCreditNpcs"],
                       quest.get("itemNpcs", []))
        object_ids.update(quest["startObjects"], quest["endObjects"], quest["useObjects"], quest.get("itemObjects", []))
    npcs = {i: data.npcs[i] for i in sorted(npc_ids) if i in data.npcs}
    objects = {i: data.objects[i] for i in sorted(object_ids) if i in data.objects}
    used_zones = {q.get("zoneId") for q in quests.values()}
    used_zones |= {e["center"]["zone"] for e in list(npcs.values()) + list(objects.values()) if e.get("center")}
    item_ids = {i for q in quests.values() for i in q["collectItems"]}
    return Dataset(
        quests=quests,
        npcs=npcs,
        objects=objects,
        zones={z: data.zones[z] for z in sorted(z for z in used_zones if z) if z in data.zones},
        # The addon only needs item names (for step text); drop lists stay offline.
        items={i: {"id": i, "name": data.items[i]["name"]} for i in sorted(item_ids) if i in data.items},
    )
