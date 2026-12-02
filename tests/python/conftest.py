"""Shared fixtures: a miniature QuestieDB checkout in the real export format."""

from __future__ import annotations

from pathlib import Path

import pytest

QUEST_FIELDS = [
    "name", "startedBy", "finishedBy", "requiredLevel", "questLevel", "requiredRaces", "requiredClasses",
    "objectivesText", "triggerEnd", "objectives", "sourceItemId", "preQuestGroup", "preQuestSingle",
    "childQuests", "inGroupWith", "exclusiveTo", "zoneOrSort", "requiredSkill", "requiredMinRep",
    "requiredMaxRep", "requiredSourceItems", "nextQuestInChain", "questFlags", "specialFlags", "parentQuest",
    "reputationReward", "breadcrumbForQuestId", "breadcrumbs", "extraObjectives", "requiredSpell",
    "requiredSpecialization", "requiredMaxLevel", "availableUntilCompleted", "availableStartingWith",
    "requiredRanks", "disabledByQuest",
]
NPC_FIELDS = [
    "name", "minLevelHealth", "maxLevelHealth", "minLevel", "maxLevel", "rank", "spawns", "waypoints", "zoneID",
    "questStarts", "questEnds", "factionID", "friendlyToFaction", "subName", "npcFlags",
]
OBJECT_FIELDS = ["name", "questStarts", "questEnds", "spawns", "zoneID", "factionID", "waypoints"]
ITEM_FIELDS = [
    "name", "npcDrops", "objectDrops", "itemDrops", "startQuest", "questRewards", "flags", "foodType", "itemLevel",
    "requiredLevel", "ammoType", "class", "subClass", "vendors", "relatedQuests", "teachesSpell",
]

# Rows 2 and 867 are copied verbatim from QuestieDB data/Forever/foreverQuestDB.lua
# (QuestieDB 8c4574e62938486bafb57357125b48efe81fb25d). The rest are synthetic.
QUEST_ROWS = {
    2: '{"Sharptalon\'s Claw",{nil,nil,{16305}},{{12696}},20,30,8589934770,nil,{"Bring Sharptalon\'s Claw to '
       'Senani Thunderheart at Splintertree Post, Ashenvale."},nil,nil,16305,nil,{6383},nil,{23,24},nil,331,nil,nil,'
       'nil,nil,nil,nil,nil,nil,{{81,250}}}',
    867: '{"Harpy Raiders",{{3449}},{{3449}},12,15,8589934770,nil,{"Collect 8 Witchwing talons.","","Return them to '
         'Darsok Swiftdagger at the Crossroads."},nil,{nil,nil,{{5064}}},nil,nil,nil,nil,nil,nil,17,nil,nil,nil,nil,'
         '875,8,nil,nil,{{76,250}}}',
    # Alliance-only quest (classic all-Alliance mask + Skyborne Alliance).
    9001: '{"Alliance Errand",{{9100}},{{9100}},25,27,4294967373,nil,{"Do a thing."}}',
    # Horde quest with a kill objective, a kill-credit objective, a prerequisite and an exclusive partner.
    9002: '{"Kill Things",{{9101}},{{9101}},24,26,0,nil,{"Kill 10."},nil,{{{9200,"Bristleback slain"}},nil,nil,nil,'
          '{{{9201,9202},9203,"Totem destroyed",1}}},nil,nil,{867},nil,nil,{9003},17}',
    9003: '{"Other Branch",{{9101}},{{9101}},24,26,0,nil,{"Kill 10 others."},nil,nil,nil,nil,nil,nil,nil,{9002},17}',
    # Quest started by an object and finished at an NPC with no spawns.
    9004: '{"Odd Stone",{nil,{9300}},{{9102}},30,32,0}',
    # Item that only comes out of a container.
    9008: '{"Lucky Charms",{{9101}},{{9101}},24,26,0,nil,nil,nil,{nil,nil,{{9901}}},nil,nil,nil,nil,nil,nil,17}',
    # Dungeon quest (zoneOrSort = Wailing Caverns).
    9007: '{"Deep Trouble",{{9101}},{{9101}},22,24,0,nil,{"Go deep."},nil,nil,nil,nil,nil,nil,nil,nil,718}',
}
NPC_ROWS = {
    3449: '{"Darsok Swiftdagger",nil,nil,19,19,0,{[17]={{51.94,30.31}}},nil,17,{867},{867},nil,"H"}',
    12696: '{"Senani Thunderheart",nil,nil,40,40,0,{[331]={{12.17,34.47}}},nil,331,nil,{2},nil,"H"}',
    5064: '{"Witchwing Slayer",nil,nil,14,15,0,{[17]={{43.5,24.1},{44.0,25.0,1}}},nil,17}',
    9100: '{"Alliance Giver",nil,nil,30,30,0,{[1519]={{50,50}}},nil,1519,{9001},{9001},nil,"A"}',
    # Spawns in a sub-zone (380, The Crossroads) so parent-zone mapping is exercised.
    9101: '{"Horde Giver",nil,nil,30,30,0,{[380]={{45,40}}},nil,17,{9002,9003,9007},{9002,9003,9007},nil,"H"}',
    9102: '{"Lost Hermit",nil,nil,30,30,0,nil,nil,17,nil,{9004},nil,"H"}',
    9200: '{"Bristleback",nil,nil,24,25,0,{[17]={{40,60},{41,61}}},nil,17}',
    9203: '{"Totem Base",nil,nil,24,24,0,{[17]={{42,62}}},nil,17}',
}
OBJECT_ROWS = {
    9300: '{"Odd Stone",{9004},nil,{[17]={{30,30}}},17}',
    9301: '{"Talon Cache",nil,nil,{[17]={{44,26}}},17}',
}
ITEM_ROWS = {
    # Witchwing Talon: dropped by Witchwing Slayers (in quest 867's zone) and by a far-away NPC; also in a cache.
    5064: '{"Witchwing Talon",{5064,12696},{9301}}',
    16305: '{"Sharptalon\'s Claw"}',
    # Comes out of a container (9902), which is dropped by Bristlebacks.
    9901: '{"Lucky Charm",nil,nil,{9902}}',
    9902: '{"Bristleback Pouch",{9200}}',
}
QUESTXP_CLASSIC = """--! generated
local QuestXP = QuestieLoader:ImportModule("QuestXP");
QuestXP.db = {
  [2] = {30, 2450}, -- Classic: 30: 2450->2450
  [867] = {15, 1050}, -- Classic: 15
  [9002] = {26, 1650},
}
"""
ZONES_AREA_TO_UIMAP = """local ZoneDB = QuestieLoader:ImportModule("ZoneDB")

ZoneDB.private.areaIdToUiMapIdOverride = [[return {
    [0] = 0, -- Existing fail-safe
    [17] = 1413, -- override wins
}]]

ZoneDB.private.areaIdToUiMapId = [[return {
    [17] = 9999, -- The Barrens
    [331] = 1440, -- Ashenvale
    [400] = 1441, -- Thousand Needles
    [718] = 279, -- Referenced dungeon area 718
    [1519] = 1453, -- Stormwind City
}]]
"""
ZONES_SUBZONES = """local ZoneDB = QuestieLoader:ImportModule("ZoneDB")
ZoneDB.private.subZoneToParentZoneOverride = [[return {
    [381] = 380, -- nested sub-zone -> The Crossroads
}]]

ZoneDB.private.subZoneToParentZone = [[return {
    [380] = 17, -- The Crossroads -> The Barrens
}]]
"""
ZONES_DUNGEONS = """local dungeons = {
    [491] = {"Razorfen Kraul",{1717},17,{{17, 42.9, 90.2}}}, -- quests are 1717
    [718] = {"Wailing Caverns",nil,17,{{17, 46, 36.5}}},
}
"""
QUESTXP_TRACES = """QuestXP.db[9003] = {26, 1700}
QuestXP.db[9002] = {26, 1750}
"""


def render_export(entity: str, fields: list[str], rows: dict[int, str], authored: bool = True) -> str:
    lines = [
        f"-- Generated Forever {entity.capitalize()} static data. Do not edit.",
        "-- Base -> inherited corrections -> generated base -> traces"
        + (" -> authored corrections." if authored else ". Authored corrections excluded."),
        "-- No Dynamic Corrections, Derived Passes, localization or getter normalization.",
        f"local {entity} = {{}}",
    ]
    lines += [f"-- [{i}] = {name}" for i, name in enumerate(fields, start=1)]
    lines += [f"{entity}[{rid}]={rows[rid]}" for rid in sorted(rows)]
    lines.append(f"return {entity}\n")
    return "\n".join(lines)


def make_questiedb(root: Path, quest_rows=None, authored=True) -> Path:
    export = root / "src" / "corrections" / "Forever" / "combined"
    export.mkdir(parents=True)
    (export / "foreverQuestDB.lua").write_text(
        render_export("quest", QUEST_FIELDS, quest_rows or QUEST_ROWS, authored), encoding="utf-8")
    (export / "foreverNpcDB.lua").write_text(render_export("npc", NPC_FIELDS, NPC_ROWS, authored), encoding="utf-8")
    (export / "foreverObjectDB.lua").write_text(
        render_export("object", OBJECT_FIELDS, OBJECT_ROWS, authored), encoding="utf-8")
    (export / "foreverItemDB.lua").write_text(render_export("item", ITEM_FIELDS, ITEM_ROWS, authored), encoding="utf-8")
    xp = root / "support" / "Forever" / "QuestXP"
    xp.mkdir(parents=True)
    (xp / "xpDB-classic.lua").write_text(QUESTXP_CLASSIC, encoding="utf-8")
    (xp / "xpDB-traces.lua").write_text(QUESTXP_TRACES, encoding="utf-8")
    zones = root / "support" / "Forever" / "Zones"
    zones.mkdir(parents=True)
    (zones / "areaIdToUiMapId.lua").write_text(ZONES_AREA_TO_UIMAP, encoding="utf-8")
    (zones / "subZoneToParentZone.lua").write_text(ZONES_SUBZONES, encoding="utf-8")
    (zones / "dungeons.lua").write_text(ZONES_DUNGEONS, encoding="utf-8")
    return root


@pytest.fixture
def questiedb(tmp_path: Path) -> Path:
    return make_questiedb(tmp_path / "QuestieDB")


@pytest.fixture
def repo_lua() -> str | None:
    """The repo's Lua 5.1 interpreter, if bootstrap has been run."""
    root = Path(__file__).resolve().parents[2] / ".tools" / "lua51" / "bin"
    for name in ("lua.exe", "lua"):
        if (root / name).exists():
            return str(root / name)
    return None
