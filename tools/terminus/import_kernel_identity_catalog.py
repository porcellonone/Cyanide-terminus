#!/usr/bin/env python3
"""Build the full in-range kernel identity catalog from ios-offsets-db.

Reads data/builds/*/*.json and writes every public iOS 27.0 to 27.2.1 build
(24A/24B trains) to kernel_identity_catalog.json. Entries carry the inner
com.apple.kernel UUID and the Darwin/XNU tokens from kern.version. Alias rows
with no directly verified kernel keep an empty UUID, so the resolver never
downloads an unpublished image for them.

usage: import_kernel_identity_catalog.py <ios-offsets-db checkout> [--check]
--check exits 1 when the committed catalog differs from the database.
"""
import json
import pathlib
import sys

HERE = pathlib.Path(__file__).resolve().parent
OUT = HERE / "kernel_identity_catalog.json"


def in_range(version, build):
    parts = []
    for piece in (version or "").split("."):
        if not piece.isdigit():
            return False
        parts.append(int(piece))
    if len(parts) < 2 or parts[0] != 27:
        return False
    if parts[1] > 2 or (parts[1] == 2 and len(parts) > 2 and parts[2] > 1):
        return False
    return build.startswith("24A") or build.startswith("24B")


def load(db):
    entries = []
    for path in sorted((db / "data/builds").glob("*/*.json")):
        data = json.loads(path.read_text())
        machine = data.get("device")
        build = data.get("build")
        version = data.get("version")
        kernel = data.get("kernel") or {}
        if not machine or not build or not in_range(version, build):
            continue
        entries.append({
            "machine": machine,
            "build": build,
            "kernelUUID": (kernel.get("uuid") or "").upper(),
            "darwinVersion": kernel.get("darwin_version") or "",
            "xnuVersion": kernel.get("xnu_version") or "",
        })
    entries.sort(key=lambda r: (r["machine"], r["build"]))
    return entries


def render(entries):
    return json.dumps({
        "schema": 1,
        "source": "Ping-2o/ios-offsets-db data/builds: iOS 27.0-27.2.1, 24A/24B builds",
        "entries": entries,
    }, indent=2) + "\n"


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    entries = load(pathlib.Path(sys.argv[1]))
    text = render(entries)
    check = "--check" in sys.argv
    if check:
        if not OUT.is_file() or OUT.read_text() != text:
            print("out of date:", OUT.name)
            sys.exit(1)
        print(f"{len(entries)} entries up to date")
        return
    OUT.write_text(text)
    print(f"wrote {len(entries)} entries to {OUT.name}")


if __name__ == "__main__":
    main()
