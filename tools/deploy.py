"""Copy the LevelPath addon folders into the game's AddOns folder.

Usage:
    python tools/deploy.py [--addons-dir PATH] [--dry-run]

It only ever writes folders whose names start with "LevelPath", and never touches any other addon.
Sources: addon/LevelPath* (hand-written) and build/addon/LevelPath* (generated data packs).
"""

from __future__ import annotations

import argparse
import shutil
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from addons_dir import AddonsDirError, existing_addons_dir  # noqa: E402

REPO_ROOT = Path(__file__).resolve().parent.parent
PREFIX = "LevelPath"
IGNORE = shutil.ignore_patterns("*.pyc", "__pycache__", ".DS_Store", "Thumbs.db")


def find_sources(repo_root: Path = REPO_ROOT) -> list[Path]:
    """Addon folders to deploy, sorted by name. Generated packs come from build/addon."""
    sources: list[Path] = []
    for parent in (repo_root / "addon", repo_root / "build" / "addon"):
        if parent.is_dir():
            sources.extend(p for p in parent.iterdir() if p.is_dir() and p.name.startswith(PREFIX))
    names = [p.name for p in sources]
    duplicates = sorted({n for n in names if names.count(n) > 1})
    if duplicates:
        raise RuntimeError(f"Addon folder(s) exist in both addon/ and build/addon/: {duplicates}")
    return sorted(sources, key=lambda p: p.name)


def deploy(sources: list[Path], addons_dir: Path, dry_run: bool = False, log=print) -> list[Path]:
    """Replace each source's folder in addons_dir. Returns the destination folders."""
    destinations = []
    for src in sources:
        if not src.name.startswith(PREFIX):
            raise ValueError(f"Refusing to deploy non-LevelPath folder: {src.name}")
        dest = addons_dir / src.name
        destinations.append(dest)
        action = "replace" if dest.exists() else "create"
        log(f"{'[dry run] ' if dry_run else ''}{action} {dest}")
        if dry_run:
            continue
        staging = addons_dir / f".{src.name}.staging"
        if staging.exists():
            shutil.rmtree(staging)
        shutil.copytree(src, staging, ignore=IGNORE)
        if dest.exists():
            shutil.rmtree(dest)
        staging.rename(dest)
    return destinations


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--addons-dir", help="AddOns folder (overrides LEVELPATH_ADDONS_DIR and the default)")
    parser.add_argument("--dry-run", action="store_true", help="show what would be copied without copying")
    args = parser.parse_args(argv)

    try:
        addons_dir = existing_addons_dir(args.addons_dir)
    except AddonsDirError as err:
        print(f"error: {err}", file=sys.stderr)
        return 2

    sources = find_sources()
    if not sources:
        print("error: no LevelPath addon folders found to deploy", file=sys.stderr)
        return 2
    deploy(sources, addons_dir, dry_run=args.dry_run)
    if not args.dry_run:
        print("Done. /reload in game to pick up changes; restart the game if an addon folder was newly created.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
