"""Builds the files of a VendorFlip release into dist/:

    VendorFlip-<version>.zip   the add-on folder (what goes into Interface\\AddOns), with LICENSE
    release.json               tells add-on managers (instawow, WowUp) the zip is for WoW Forever
    RELEASE_NOTES.md           this version's part of CHANGELOG.md, plus install lines
    stage/VendorFlip/          the same files unzipped (the Tests run offers them as a download)

Before building it checks that VendorFlip.toc and Core.lua carry the same version (and the tag,
when one is given), that every file the TOC lists exists, and that CHANGELOG.md describes the
version. Needs only Python 3.9+, no packages.

Usage (from the repository folder):
    python tools/build.py               # a test build of the current files
    python tools/build.py --tag v2.2.0  # a release build: the tag must match the version
"""

import argparse
import json
import os
import re
import shutil
import sys
import time
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
NAME = "VendorFlip"
SRC = ROOT / NAME
DIST = ROOT / "dist"
DEFAULT_REPO = "boktai1000/VendorFlip"
# instawow treats interface numbers 16000-19999 as WoW Forever ("forever" in release.json).
FOREVER_INTERFACES = range(16000, 20000)
IN_ACTIONS = os.environ.get("GITHUB_ACTIONS") == "true"


def fail(message):
    print(f"::error::{message}" if IN_ACTIONS else f"ERROR: {message}", file=sys.stderr)
    sys.exit(1)


def warn(message):
    print(f"::warning::{message}" if IN_ACTIONS else f"WARNING: {message}", file=sys.stderr)


def toc_field(toc_text, key):
    m = re.search(rf"^##\s*{re.escape(key)}\s*:\s*(.+?)\s*$", toc_text, re.MULTILINE)
    return m.group(1) if m else None


def changelog_section(version):
    """The lines under '## <version>' (or '## [<version>]') up to the next '## ' heading."""
    path = ROOT / "CHANGELOG.md"
    if not path.exists():
        return None
    lines = path.read_text(encoding="utf-8").splitlines()
    heading = re.compile(r"^##\s+\[?v?([^\]\s]+)\]?")
    start = None
    for i, line in enumerate(lines):
        m = heading.match(line)
        if m and start is None and m.group(1) == version:
            start = i + 1
        elif start is not None and line.startswith("## "):
            return "\n".join(lines[start:i]).strip()
    if start is not None:
        return "\n".join(lines[start:]).strip()
    return None


BLOCK_START = re.compile(r"^(\s*[-*+] |\s*\d+[.)] |#|>|\||```|---|\s*$)")
LIST_ITEM = re.compile(r"^\s*([-*+] |\d+[.)] )")


def unwrap(text):
    """Joins lines wrapped for the file into one line each: GitHub shows every line break of a
    release's notes, so a wrapped bullet would show broken in two."""
    out, in_code = [], False
    for line in text.splitlines():
        if line.startswith("```"):
            in_code = not in_code
            out.append(line)
        elif in_code or not out or BLOCK_START.match(line) or not out[-1].strip():
            out.append(line)
        elif BLOCK_START.match(out[-1]) and not LIST_ITEM.match(out[-1]):
            out.append(line)  # after a heading, quote, table row or rule: a new line
        else:
            out[-1] = out[-1].rstrip() + " " + line.strip()
    return "\n".join(out)


def main():
    parser = argparse.ArgumentParser(description="Build the VendorFlip release files into dist/.")
    parser.add_argument("--tag", help="release tag, e.g. v2.2.0 (must match the version in the files)")
    args = parser.parse_args()

    toc_path = SRC / f"{NAME}.toc"
    if not toc_path.exists():
        fail(f"{toc_path.relative_to(ROOT)} not found")
    toc = toc_path.read_text(encoding="utf-8")
    version = toc_field(toc, "Version")
    interface = toc_field(toc, "Interface")
    if not version:
        fail(f"no '## Version:' line in {NAME}/{NAME}.toc")
    if not interface or not interface.isdigit():
        fail(f"no '## Interface:' number in {NAME}/{NAME}.toc")
    interface = int(interface)

    core = (SRC / "Core.lua").read_text(encoding="utf-8")
    m = re.search(r'ns\.VERSION\s*=\s*"([^"]+)"', core)
    if not m:
        fail(f'no ns.VERSION = "..." line in {NAME}/Core.lua')
    if m.group(1) != version:
        fail(
            f"version mismatch: {NAME}.toc says {version}, Core.lua says {m.group(1)}. "
            "Put the same version in both."
        )

    if args.tag:
        tag_version = args.tag[1:] if args.tag[:1] in ("v", "V") else args.tag
        if tag_version != version:
            fail(
                f"the tag {args.tag} does not match the version in the files ({version}). "
                f"Either set ## Version: {tag_version} in {NAME}.toc and ns.VERSION in Core.lua, "
                f"or use the tag v{version}."
            )

    if interface not in FOREVER_INTERFACES:
        fail(f"## Interface: {interface} is not a WoW Forever number (16000-19999); release.json would be wrong")

    listed = [l.strip() for l in toc.splitlines() if l.strip() and not l.startswith("#")]
    missing = [f for f in listed if not (SRC / f).is_file()]
    if missing:
        fail(f"{NAME}.toc lists files that don't exist: {', '.join(missing)}")

    notes = changelog_section(version)
    if not notes:
        message = f"CHANGELOG.md has no '## {version}' section (with text under it)"
        if args.tag:
            fail(message + ". Add one: it becomes the release notes.")
        warn(message)
        notes = "_No changelog entry._"

    # Stage the add-on folder: every file of VendorFlip/ (no hidden files) plus LICENSE.
    if DIST.exists():
        shutil.rmtree(DIST)
    stage = DIST / "stage" / NAME
    stage.mkdir(parents=True)
    files = sorted(p for p in SRC.iterdir() if p.is_file() and not p.name.startswith("."))
    for p in files:
        shutil.copy2(p, stage / p.name)
    license_path = ROOT / "LICENSE"
    if license_path.exists():
        shutil.copy2(license_path, stage / "LICENSE")
    else:
        warn("no LICENSE file at the repository root")
    staged = sorted(p for p in stage.iterdir() if p.is_file())

    # The zip: entries "VendorFlip/<file>" with forward slashes (instawow needs them).
    zip_name = f"{NAME}-{version}.zip"
    zip_path = DIST / zip_name
    stamp = time.localtime()[:6]
    with zipfile.ZipFile(zip_path, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        folder = zipfile.ZipInfo(f"{NAME}/", date_time=stamp)
        folder.external_attr = (0o40755 << 16) | 0x10
        z.writestr(folder, b"")
        for p in staged:
            info = zipfile.ZipInfo(f"{NAME}/{p.name}", date_time=stamp)
            info.compress_type = zipfile.ZIP_DEFLATED
            info.external_attr = 0o100644 << 16
            z.writestr(info, p.read_bytes())

    release_json = {
        "releases": [
            {
                "name": NAME,
                "version": args.tag or version,
                "filename": zip_name,
                "nolib": False,
                "metadata": [{"flavor": "forever", "interface": interface}],
            }
        ]
    }
    (DIST / "release.json").write_text(json.dumps(release_json, indent=2) + "\n", encoding="utf-8")

    repo = os.environ.get("GITHUB_REPOSITORY") or DEFAULT_REPO
    footer = (
        "\n\n---\n\n"
        f"**Install:** `instawow install github:{repo}`, or download `{zip_name}` below and "
        "extract it into `World of Warcraft\\_forever_\\Interface\\AddOns\\` "
        f"(you should get `AddOns\\{NAME}\\{NAME}.toc`). Update with `instawow update`.\n"
    )
    (DIST / "RELEASE_NOTES.md").write_text(unwrap(notes) + footer, encoding="utf-8")

    output = os.environ.get("GITHUB_OUTPUT")
    if output:
        with open(output, "a", encoding="utf-8") as fh:
            fh.write(f"version={version}\nzip={zip_path.relative_to(ROOT).as_posix()}\n")

    size = zip_path.stat().st_size
    print(f"{NAME} {version} (interface {interface})" + (f", tag {args.tag}" if args.tag else ", test build"))
    print(f"  dist/{zip_name}  ({size:,} bytes, {len(staged)} files)")
    for p in staged:
        print(f"    {NAME}/{p.name}")
    print("  dist/release.json  (flavor: forever)")
    print("  dist/RELEASE_NOTES.md")


if __name__ == "__main__":
    main()
