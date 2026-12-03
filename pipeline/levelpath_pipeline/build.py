"""Command line: build a data pack from a QuestieDB checkout.

    python -m levelpath_pipeline build --questiedb PATH [--faction Horde] [--levels 20-40] [--out build/addon]

Before running, produce QuestieDB's merged Forever export inside the QuestieDB checkout:
    lua tools/export-forever.lua --include-authored
(or pass --run-export to have this command run it with the repo's Lua). Use a pinned QuestieDB
commit; the commit hash is recorded in the pack's metadata.
"""

from __future__ import annotations

import argparse
import subprocess
import sys
from pathlib import Path

from . import emit_lua, questiedb_export, questxp, zones
from .model import FACTION_RACES, annotate, build_dataset, select_pack
from .validate import ERROR, errors, validate

REPO_ROOT = Path(__file__).resolve().parents[2]


def parse_levels(text: str | None) -> tuple[int, int] | None:
    if not text:
        return None
    try:
        lo, hi = (int(p) for p in text.split("-", 1))
    except ValueError as err:
        raise argparse.ArgumentTypeError(f"levels must look like 20-40, got {text!r}") from err
    if not 1 <= lo <= hi:
        raise argparse.ArgumentTypeError(f"bad level range {text!r}")
    return lo, hi


def git_revision(path: Path) -> str | None:
    try:
        out = subprocess.run(["git", "-C", str(path), "rev-parse", "HEAD"], capture_output=True, text=True,
                             check=True)
        return out.stdout.strip()
    except (OSError, subprocess.CalledProcessError):
        return None


def default_lua() -> str:
    bin_dir = REPO_ROOT / ".tools" / "lua51" / "bin"
    for name in ("lua.exe", "lua.bat", "lua"):
        if (bin_dir / name).exists():
            return str(bin_dir / name)
    return "lua"


QUESTIEDB_REF = REPO_ROOT / "questiedb.ref"


def pinned_ref(ref_file: Path = QUESTIEDB_REF) -> str | None:
    try:
        return ref_file.read_text(encoding="utf-8").strip() or None
    except OSError:
        return None


def unpinned_reason(questiedb: Path, expected: str | None, runner=subprocess.run) -> str | None:
    """Why the checkout is not the reviewed, pinned QuestieDB commit, or None when it is.

    --run-export executes the checkout's own Lua code, so it should only run code we pinned: the
    commit in questiedb.ref, with no local changes to tracked files.
    """
    if not expected:
        return "questiedb.ref is missing or empty"

    def git(*args):
        return runner(["git", "-C", str(questiedb), *args], capture_output=True, text=True, check=True).stdout.strip()

    try:
        head = git("rev-parse", "HEAD")
        changed = git("status", "--porcelain", "--untracked-files=no")
    except (OSError, subprocess.CalledProcessError):
        return f"{questiedb} is not a git checkout"
    if head != expected:
        return f"QuestieDB is at {head}, but questiedb.ref pins {expected}"
    if changed:
        return "QuestieDB has local changes to tracked files:\n" + changed
    return None


def run_export(questiedb: Path, lua: str) -> None:
    cmd = [lua, "tools/export-forever.lua", "--include-authored"]
    print("+", " ".join(cmd), f"(in {questiedb})", flush=True)
    subprocess.check_call(cmd, cwd=questiedb)


def build(args) -> int:
    questiedb = Path(args.questiedb).resolve()
    if args.run_export:
        reason = unpinned_reason(questiedb, pinned_ref())
        if reason and not args.allow_unpinned:
            print(f"error: refusing to run QuestieDB's exporter: {reason}\n"
                  f"Check out the pinned commit (git -C {questiedb} checkout $(cat questiedb.ref)), "
                  "or pass --allow-unpinned if you have reviewed this checkout.", file=sys.stderr)
            return 2
        if reason:
            print(f"warning: running an unpinned QuestieDB exporter: {reason}", file=sys.stderr)
        run_export(questiedb, args.lua or default_lua())
    export_dir = Path(args.export_dir) if args.export_dir else questiedb / questiedb_export.EXPORT_SUBDIR

    tables = questiedb_export.load_export_dir(export_dir)
    if not tables["quest"].authored_included:
        print("warning: export excludes QuestieDB's authored Forever corrections; "
              "re-run the exporter with --include-authored", file=sys.stderr)
    xp = questxp.load_questxp(questiedb)
    data = annotate(build_dataset(tables, xp), zones.load_zones(questiedb))
    pack = select_pack(data, args.faction, args.levels)

    issues = validate(pack)
    for issue in issues:
        if issue.severity == ERROR or args.verbose:
            print(issue, file=sys.stderr)
    warning_count = len(issues) - len(errors(issues))
    print(f"validation: {len(errors(issues))} errors, {warning_count} warnings"
          + ("" if args.verbose else " (use --verbose to list warnings)"))
    if errors(issues):
        print("error: validation failed; no pack written", file=sys.stderr)
        return 1

    meta = {
        "version": "forever",
        "levels": list(args.levels) if args.levels else None,
        "source": {"questiedb": git_revision(questiedb), "authoredCorrections": tables["quest"].authored_included},
    }
    folder = emit_lua.write_pack(Path(args.out), pack, args.faction, meta)
    print(f"wrote {folder}: {len(pack.quests)} quests, {len(pack.npcs)} NPCs, {len(pack.objects)} objects, "
          f"{len(pack.zones)} zones, {len(pack.items)} items")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="levelpath_pipeline", description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    b = sub.add_parser("build", help="build a data pack")
    b.add_argument("--questiedb", required=True, help="path to a QuestieDB checkout")
    b.add_argument("--export-dir", help="folder with the exported forever*DB.lua files (default: inside --questiedb)")
    b.add_argument("--faction", default="Horde", choices=sorted(FACTION_RACES))
    b.add_argument("--levels", type=parse_levels, default=None, help="quest level range, e.g. 20-40")
    b.add_argument("--out", default=str(REPO_ROOT / "build" / "addon"))
    b.add_argument("--run-export", action="store_true", help="run QuestieDB's exporter first")
    b.add_argument("--allow-unpinned", action="store_true",
                   help="let --run-export run a QuestieDB checkout that is not the commit in questiedb.ref")
    b.add_argument("--lua", help="Lua 5.1 executable for --run-export (default: the repo's .tools Lua)")
    b.add_argument("--verbose", action="store_true")
    args = parser.parse_args(argv)
    if args.command == "build":
        return build(args)
    return 2


if __name__ == "__main__":
    sys.exit(main())
