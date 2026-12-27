#!/usr/bin/env python3
"""Terminus profiles use carriers that fit their ANE driver, and ship them intact."""
import hashlib, pathlib, re, sys
SRC = pathlib.Path(__file__).resolve().parents[2] / "Cyanide" / "terminus"
text = (SRC / "sources/krw/target_profile.m").read_text()
bad = 0
for block in re.split(r"(?=\.identifier = \")", text)[1:]:
    name = re.match(r'\.identifier = "([^"]+)', block)[1]
    get = lambda key: (re.search(rf'\.{key} =\s*"?([^",\s]+)', block) or [0, "0"])[1]
    wrong = []
    # The driver with the result at plane 93 needs the two-map zero and composed writes.
    if get("writeLowPlane") == "93":
        if get("zeroMapCount") != "2": wrong.append("needs a two-map zero")
        if "KRWCapabilityTransientZeroWrite" not in block: wrong.append("needs composed writes")
        if (get("readSinkLowPlane"), get("readPostObjectLinkOffset")) != ("237", "0x2710"): wrong.append("read planes")
    if ("KRWCapabilityTransientZeroWrite" in block) == ("KRWCapabilityNoTargetZero" in block) and "ArbitraryMappedWrite" in block:
        wrong.append("claims both or neither write route")
    for kind in ("read", "write", "exactWrite", "zero"):
        file = SRC / "resources" / (get(kind + "Template") + ".hwx")
        if not file.is_file(): wrong.append(f"{file.name} missing"); continue
        data = file.read_bytes()
        if (len(data), hashlib.sha256(data).hexdigest()) != (int(get(kind + "TemplateSize")), get(kind + "TemplateSHA256")):
            wrong.append(f"{file.name} size or hash")
    bad += bool(wrong)
    print("FAIL" if wrong else "ok  ", name, ", ".join(wrong))
sys.exit(bool(bad))
