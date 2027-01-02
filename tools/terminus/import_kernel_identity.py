#!/usr/bin/env python3
"""Import inner-kernel identity into the device profiles.

Reads data/builds/<device>/<version>_<build>.json from an ios-offsets-db
checkout and adds these fields next to kernel_sha256:

  kernel_uuid            com.apple.kernel LC_UUID; "" for an unverified alias
  kernel_darwin_version  kernel.darwin_version (the "Darwin Kernel Version"
                         token in kern.version)
  kernel_xnu_version     kernel.xnu_version (the "root:xnu-..." token)

An unverified alias has an empty kernel_uuid, so the kernelcache resolver
never selects an unpublished image by its borrowed version number.

usage: import_kernel_identity.py <ios-offsets-db checkout> [--check]
--check exits 1 when any profile is missing the current database identity.
"""
import json
import pathlib
import sys

HERE = pathlib.Path(__file__).resolve().parent
PROFILES = HERE / "device_profiles"


def build_record(db, machine, build):
    directory = db / "data/builds" / machine.replace(",", "_")
    matches = sorted(directory.glob(f"*_{build}.json"))
    if len(matches) != 1:
        return None
    kernel = json.loads(matches[0].read_text()).get("kernel") or {}
    return {
        "kernel_uuid": (kernel.get("uuid") or "").upper(),
        "kernel_darwin_version": kernel.get("darwin_version") or "",
        "kernel_xnu_version": kernel.get("xnu_version") or "",
    }


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    db = pathlib.Path(sys.argv[1])
    check = "--check" in sys.argv
    changed = 0
    missing = []
    for path in sorted(PROFILES.glob("*.json")):
        if path.name == "allproc-anchors.json":
            continue
        data = json.loads(path.read_text())
        machine, build = data.get("machine"), data.get("build")
        if not machine or not build:
            sys.exit(f"{path}: machine/build missing")
        identity = build_record(db, machine, build)
        if identity is None:
            missing.append(f"{machine}/{build}")
            continue
        differs = any(data.get(k) != v for k, v in identity.items())
        if not differs:
            continue
        changed += 1
        if check:
            print(f"out of date: {path.name}")
            continue
        data.update(identity)
        path.write_text(json.dumps(data, indent=2) + "\n")
        print(f"updated: {path.name}")
    if missing:
        print(f"missing build metadata: {', '.join(missing)}")
    print(f"{changed} profile(s) {'out of date' if check else 'updated'}")
    if (check and changed) or missing:
        sys.exit(1)


if __name__ == "__main__":
    main()
