"""Read QuestieDB's merged Forever export (tools/export-forever.lua --include-authored).

Each export file looks like:

    -- Generated Forever Quest static data. Do not edit.
    -- ...
    local quest = {}
    -- [1] = name
    -- [2] = startedBy
    ...
    quest[2]={"Sharptalon's Claw",{nil,nil,{16305}},...}
    return quest

Field names are read from the file's own header, so a schema change upstream cannot silently shift
columns: a row with a field index the header does not name is an error.
"""

from __future__ import annotations

import re
from dataclasses import dataclass, field
from pathlib import Path

from . import lua_literal

ENTITY_FILES = {
    "quest": "foreverQuestDB.lua",
    "npc": "foreverNpcDB.lua",
    "object": "foreverObjectDB.lua",
    "item": "foreverItemDB.lua",
}

# Where the exporter writes, relative to a QuestieDB checkout.
EXPORT_SUBDIR = Path("src/corrections/Forever/combined")

_HEADER_FIELD = re.compile(r"^--\s*\[(\d+)\]\s*=\s*([A-Za-z_][A-Za-z0-9_]*)\s*$")
_LOCAL_DECL = re.compile(r"^local\s+([a-z]+)\s*=\s*\{\}\s*$")
_ROW = re.compile(r"^([a-z]+)\[(-?\d+)\]\s*=\s*(\{.*)$")
_RETURN = re.compile(r"^return\s+([a-z]+)\s*$")


class ExportFormatError(ValueError):
    pass


@dataclass
class EntityTable:
    entity: str
    fields: dict[int, str]
    rows: dict[int, dict[str, object]] = field(default_factory=dict)
    authored_included: bool = False


def parse_export(text: str, source: str = "<export>") -> EntityTable:
    """Parse one export file's text into named-field rows."""
    entity = None
    fields: dict[int, str] = {}
    rows: dict[int, dict[str, object]] = {}
    authored = False
    returned = False

    for lineno, raw in enumerate(text.splitlines(), start=1):
        line = raw.strip()
        if not line:
            continue

        def fail(message: str, lineno: int = lineno) -> ExportFormatError:
            return ExportFormatError(f"{source}:{lineno}: {message}")

        if returned:
            raise fail("content after the final return")
        if line.startswith("--"):
            m = _HEADER_FIELD.match(line)
            if m:
                fields[int(m.group(1))] = m.group(2)
            elif "-> authored corrections." in line:
                authored = True
            continue
        m = _LOCAL_DECL.match(line)
        if m:
            entity = m.group(1)
            continue
        m = _ROW.match(line)
        if m:
            if entity is None or m.group(1) != entity:
                raise fail(f"row for {m.group(1)!r} before or outside 'local {m.group(1)} = {{}}'")
            if not fields:
                raise fail("row before any field-name header")
            entity_id = int(m.group(2))
            try:
                values = lua_literal.parse(m.group(3))
            except lua_literal.LuaParseError as err:
                raise fail(f"bad row literal for id {entity_id}: {err}") from err
            rows[entity_id] = _name_row(values, fields, fail)
            continue
        m = _RETURN.match(line)
        if m:
            if m.group(1) != entity:
                raise fail(f"returns {m.group(1)!r}, expected {entity!r}")
            returned = True
            continue
        raise fail(f"unrecognized line: {line[:80]!r}")

    if entity is None:
        raise ExportFormatError(f"{source}: no 'local <entity> = {{}}' declaration")
    if not returned:
        raise ExportFormatError(f"{source}: missing final 'return {entity}' (truncated file?)")
    return EntityTable(entity=entity, fields=fields, rows=rows, authored_included=authored)


def _name_row(values, fields: dict[int, str], fail) -> dict[str, object]:
    if isinstance(values, list):
        indexed = {i + 1: v for i, v in enumerate(values) if v is not None}
    elif isinstance(values, dict):
        indexed = {k: v for k, v in values.items() if v is not None}
    else:
        raise fail("row is not a table")
    named = {}
    for index, value in indexed.items():
        if index not in fields:
            raise fail(f"field index {index} is not named in the header")
        named[fields[index]] = value
    return named


def load_export_dir(export_dir: Path, entities=("quest", "npc", "object", "item")) -> dict[str, EntityTable]:
    """Load the named entity files from an export folder."""
    tables = {}
    for entity in entities:
        path = Path(export_dir) / ENTITY_FILES[entity]
        if not path.is_file():
            raise FileNotFoundError(
                f"{path} not found. Run QuestieDB's exporter first: "
                "lua tools/export-forever.lua --include-authored (in the QuestieDB checkout)"
            )
        table = parse_export(path.read_text(encoding="utf-8"), source=str(path))
        if table.entity != entity:
            raise ExportFormatError(f"{path}: contains {table.entity!r}, expected {entity!r}")
        tables[entity] = table
    return tables
