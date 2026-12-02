import subprocess

import pytest

from levelpath_pipeline import emit_lua
from levelpath_pipeline.emit_lua import compact, lua_string, render_pack, to_lua, write_pack
from levelpath_pipeline.lua_literal import parse
from levelpath_pipeline.model import Dataset


def sample(n_quests=3):
    quests = {
        i: {"id": i, "name": f'Quest "{i}"\n', "questLevel": 20 + i % 5, "preQuestSingle": [], "baseXp": 0,
            "requiredRaces": 8589934770, "startNpcs": [100 + i]}
        for i in range(1, n_quests + 1)
    }
    npcs = {101: {"id": 101, "name": "Giver", "spawns": {17: [[51.94, 30.31]]}, "friendlyTo": "H"}}
    return Dataset(quests=quests, npcs=npcs, objects={})


def test_lua_string_escapes_round_trip():
    for text in ['plain', 'Sharptalon\'s "Claw"', "a\\b", "line\nbreak\ttab", "\x00\x01\x7f"]:
        assert parse(lua_string(text)) == text


def test_compact_drops_empty_values_but_keeps_id_and_list_positions():
    assert compact({"id": 0, "a": 0, "b": [], "c": None, "d": "", "e": False, "f": [0, None], "g": {"x": 0}}) == {
        "id": 0, "f": [0, None], "g": {}}


def test_to_lua_round_trips_through_the_parser():
    value = {"id": 5, "name": "x", "spawns": {17: [[51.94, 30.31]]}, "list": [1, 2], "flag": True, "big": 8589934770}
    assert parse(to_lua(value)) == value


def test_to_lua_quotes_keyword_and_non_identifier_keys():
    assert to_lua({"end": 1}) == '{["end"]=1}'
    assert to_lua({"a-b": 1}) == '{["a-b"]=1}'


def test_to_lua_rejects_unsupported_values():
    with pytest.raises(TypeError):
        to_lua({1, 2})
    with pytest.raises(ValueError):
        to_lua(float("inf"))


def test_render_pack_layout_and_toc():
    files = render_pack(sample(), "Horde", {"version": "forever"})
    assert set(files) == {"LevelPath_Data_Horde.toc", "Meta.lua", "Quests_001.lua", "Npcs_001.lua"}
    toc = files["LevelPath_Data_Horde.toc"]
    assert "## Interface: 16001" in toc
    assert "## LoadOnDemand: 1" in toc
    assert toc.index("Meta.lua") < toc.index("Quests_001.lua")
    assert 'counts={items=0,npcs=1,objects=0,quests=3,zones=0}' in files["Meta.lua"]


def test_rows_are_split_into_chunks(monkeypatch):
    monkeypatch.setattr(emit_lua, "ROWS_PER_FILE", 2)
    files = render_pack(sample(5), "Horde", {})
    quest_files = [f for f in sorted(files) if f.startswith("Quests")]
    assert quest_files == ["Quests_001.lua", "Quests_002.lua", "Quests_003.lua"]


def test_chunk_rows_parse_back_to_the_compacted_data():
    data = sample()
    text = render_pack(data, "Horde", {})["Quests_001.lua"]
    rows = {}
    for line in text.splitlines():
        if line.startswith("T["):
            key, literal = line.split("]=", 1)
            rows[int(key[2:])] = parse(literal)
    assert rows == {qid: compact(q) for qid, q in data.quests.items()}


def test_write_pack_replaces_stale_files(tmp_path, monkeypatch):
    monkeypatch.setattr(emit_lua, "ROWS_PER_FILE", 1)
    folder = write_pack(tmp_path, sample(3), "Horde", {})
    assert (folder / "Quests_003.lua").exists()
    monkeypatch.setattr(emit_lua, "ROWS_PER_FILE", 1500)
    write_pack(tmp_path, sample(3), "Horde", {})
    assert not (folder / "Quests_003.lua").exists()


def test_pack_loads_in_real_lua_51(tmp_path, repo_lua, monkeypatch):
    if not repo_lua:
        pytest.skip("repo Lua not installed; run python tools/bootstrap.py")
    monkeypatch.setattr(emit_lua, "ROWS_PER_FILE", 2)
    folder = write_pack(tmp_path, sample(5), "Horde", {"version": "forever", "levels": None})
    toc_files = [line for line in (folder / "LevelPath_Data_Horde.toc").read_text().splitlines()
                 if line and not line.startswith("#")]
    script = "\n".join(f'dofile([[{folder / f}]])' for f in toc_files) + """
local p = LevelPathData.Horde
local n = 0
for _ in pairs(p.quests) do n = n + 1 end
print(n, p.meta.counts.quests, p.quests[3].name, p.quests[3].requiredRaces == 8589934770,
      p.npcs[101].spawns[17][1][1], p.meta.faction)
"""
    out = subprocess.run([repo_lua, "-"], input=script, capture_output=True, text=True, check=True).stdout
    assert out.split("\t") == ["5", "5", 'Quest "3"\n', "true", "51.94", "Horde\n"]
