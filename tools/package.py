"""Build an installable zip: the addon plus its data pack(s), as top-level folders.

Usage:
    python tools/package.py [--out dist] [--allow-no-pack]

Extract the zip into the game's Interface/AddOns folder (on any OS); it creates LevelPath/ and
LevelPath_Data_<Faction>/ there. Build the data pack first (see README), or pass --allow-no-pack.
"""

from __future__ import annotations

import argparse
import re
import sys
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import deploy  # noqa: E402

REPO_ROOT = deploy.REPO_ROOT
SKIP_NAMES = {".DS_Store", "Thumbs.db"}
SKIP_SUFFIXES = {".pyc"}
# Fixed timestamp so the same inputs always give byte-identical zips.
ZIP_DATE = (2026, 1, 1, 0, 0, 0)


def toc_version(toc: Path) -> str:
    match = re.search(r"^## Version:\s*(\S+)\s*$", toc.read_text(encoding="utf-8"), re.M)
    if not match:
        raise ValueError(f"{toc} has no '## Version:' line")
    return match.group(1)


def files_in(folder: Path) -> list[Path]:
    return sorted(
        p for p in folder.rglob("*")
        if p.is_file() and p.name not in SKIP_NAMES and p.suffix not in SKIP_SUFFIXES and "__pycache__" not in p.parts
    )


def build_zip(sources: list[Path], out_path: Path) -> list[str]:
    """Write the zip; returns the archive names, folders at the top level with forward slashes."""
    out_path.parent.mkdir(parents=True, exist_ok=True)
    names = []
    with zipfile.ZipFile(out_path, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        for folder in sources:
            for path in files_in(folder):
                name = f"{folder.name}/{path.relative_to(folder).as_posix()}"
                info = zipfile.ZipInfo(name, date_time=ZIP_DATE)
                info.compress_type = zipfile.ZIP_DEFLATED
                info.external_attr = 0o644 << 16
                zf.writestr(info, path.read_bytes())
                names.append(name)
    return names


def main(argv: list[str] | None = None, repo_root: Path = REPO_ROOT) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--out", default=str(repo_root / "dist"))
    parser.add_argument("--allow-no-pack", action="store_true", help="package the addon even without a data pack")
    args = parser.parse_args(argv)

    sources = deploy.find_sources(repo_root)
    names = {p.name for p in sources}
    if "LevelPath" not in names:
        print("error: addon/LevelPath not found", file=sys.stderr)
        return 2
    if not any(n.startswith("LevelPath_Data_") for n in names) and not args.allow_no_pack:
        print("error: no data pack found in build/addon. Build one first (see README) or pass --allow-no-pack.",
              file=sys.stderr)
        return 2

    version = toc_version(repo_root / "addon" / "LevelPath" / "LevelPath.toc")
    out = Path(args.out) / f"LevelPath-{version}.zip"
    entries = build_zip(sources, out)
    print(f"wrote {out} ({len(entries)} files: {', '.join(sorted(names))})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
