#!/usr/bin/env python3
"""New device/build coverage added after issue + appledb audit:

- iPhone19,2 / iPhone19,3 / iPhone19,7 on factory/carrier labels 24A427 and
  24A8428 carry the exact 24A446 T8160 kernel compile (same kern.version
  timestamp and xnu tag) and alias to the Supported 24A446 profiles via
  KRWOffsetsBuild + krw.m imageBuild (issues #312, #2, #218; #275).
- iPad19,1 / iPad19,2 (iPad mini A20 Pro, not in the 84-model matrix) on
  iPadOS 24B8120 / 24B8156 have public IPSW images; offsets were derived
  offline from exact kernelcaches (rcfinder + XPF allproc, cross-checked
  against lara). They are Experimental-only (never Supported allowlist).
"""
import json
import pathlib
import re
import subprocess
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[2]
CY = ROOT / "Cyanide"
KRW = CY / "terminus/sources/krw"
PROFILES = ROOT / "tools/terminus/device_profiles"

H = r'''
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/sysctl.h>
static const char *gMachine, *gBuild;
static int fake_sysctlbyname(const char *name, void *out, size_t *size, void *n, size_t nl) {
    (void)n; (void)nl;
    const char *s = !strcmp(name, "hw.machine") ? gMachine : !strcmp(name, "kern.osversion") ? gBuild : NULL;
    if (!s || *size < strlen(s) + 1) return -1;
    *size = strlen(s) + 1;
    memcpy(out, s, *size);
    return 0;
}
#define sysctlbyname fake_sysctlbyname
#include "target_profile.m"
#include "offsets_24a94425.h"
uint64_t TerminusResolvedAllproc, TerminusResolvedPidHashDescriptor, TerminusResolvedPlatformTaskPolicy;
uint32_t TerminusResolvedProcTaskOffset, TerminusResolvedThreadTROOffset,
         TerminusResolvedThreadROTaskOffset, TerminusResolvedTaskSharedSlideOffset;

int main(int argc, char **argv) { @autoreleasepool {
    if (argc != 3) return 2;
    gMachine = argv[1]; gBuild = argv[2];
    const KRWTargetProfile *p = KRWTargetProfileFind(@(gMachine), @(gBuild));
    const KRWDuoRemoteCallOffsets *o = KRWDuoRemoteCallOffsetsForCurrentTarget();
    printf("profile=%s\ntarget=%s\nallproc=%s\n",
           p ? KRWTargetProfileName(p).UTF8String : "none",
           KRWDuoRemoteCallCurrentTarget() == KRWDuoRemoteCallTargetUnsupported ? "unsupported" : "supported",
           o ? "yes" : "no");
    if (o) printf("allproc_val=0x%llx\n", (unsigned long long)o->allproc);
    return 0;
} }
'''


def extract_fn(src, sig):
    s = src.index(sig)
    i = src.index("{", s)
    depth = 0
    for j in range(i, len(src)):
        if src[j] == "{":
            depth += 1
        elif src[j] == "}":
            depth -= 1
            if depth == 0:
                return src[s:j + 1]
    raise AssertionError(sig)


def main():
    manifest = (KRW / "kernel_manifest.h").read_text()
    rows = {}
    for line in manifest.splitlines():
        if not line.strip().startswith('{ "'):
            continue
        toks = [m.group(1) if m.group(1) is not None else m.group(2)
                for m in re.finditer(r'"([^"]*)"|(-?\d+)', line)]
        rows[(toks[1], toks[2])] = toks

    anchors = json.loads((PROFILES / "allproc-anchors.json").read_text())["anchors"]
    shas = {
        "24B8120": "dfae4cac385ba9cdf2a862f40260e1a778ee2fad2a3db85f50f2bfe9875bb62b",
        "24B8156": "f04b9aef52d60fb499e349a53df502b5a05ec7b291b7a06a4d9f8ac47dd5ac83",
    }

    # 1. Four new iPad mini Experimental profile rows
    for m in ("iPad19,1", "iPad19,2"):
        for b in ("24B8120", "24B8156"):
            ident = f"{m.lower()}-{b}"
            assert (m, b) in rows, f"missing manifest row {ident}"
            t = rows[(m, b)]
            # t: ident, machine, build, sha, sub, imp, plan, supp
            assert t[3] == shas[b], t
            assert int(t[4]) == 11, t
            assert int(t[6]) == 1 and int(t[7]) == 1, t  # plan=1, supported=1
            p = json.loads((PROFILES / f"{m.lower()}-{b.lower()}.json").read_text())
            assert p["runtime_validated"] is False
            assert p["terminus_plan"]["plan_supported"] is True
            assert p["terminus_plan"]["geometry_class"] == "legacy"
            assert p["evidence"]["allproc"] == "0xfffffe000b7f0940"
            assert anchors[ident]["allproc"] == "0xfffffe000b7f0940"

    # 2. Compile real target/profile and allowlist lookups
    be = (CY / "kexploit/terminus_backend.m").read_text()
    allow_fn = extract_fn(be, "static bool TerminusCyanideOffsetsSupported(")
    a13_fn = extract_fn(be, "static bool TerminusIsA13Machine(")
    extra_c = "\n".join([
        a13_fn, allow_fn,
    ])
    src = H.replace('#include "target_profile.m"',
                    '#include "target_profile.m"\n' + extra_c.replace("static bool TerminusCyanideOffsetsSupported", "static bool TerminusCyanideOffsetsSupported"))

    with tempfile.TemporaryDirectory() as tmp:
        tmp = pathlib.Path(tmp)
        c = tmp / "t.m"
        c.write_text(src)
        subprocess.run([
            "clang", "-w", "-fobjc-arc",
            "-I", str(KRW), str(c), "-framework", "Foundation", "-o", str(tmp / "t"),
        ], check=True)

        def run(m, b):
            out = subprocess.run([str(tmp / "t"), m, b], capture_output=True, text=True, check=True).stdout
            return dict(l.split("=", 1) for l in out.splitlines())

        # Supported alias pairs: profile and target must equal exact 24A446 pair
        for m in ("iPhone19,2", "iPhone19,3", "iPhone19,7"):
            base = run(m, "24A446")
            assert base["profile"] != "none" and base["target"] == "supported"
            for b in ("24A427", "24A8428"):
                got = run(m, b)
                assert got == base, (m, b, got, base)
                # alias.m in test_build_alias also covers look(); here check non-allowlist on iPhone19,4
        bad = run("iPhone19,4", "24A427")
        assert bad["profile"] == "none"

        # New iPad mini pairs: own profile row and non-zero target + allproc
        for m in ("iPad19,1", "iPad19,2"):
            for b in ("24B8120", "24B8156"):
                got = run(m, b)
                assert got["profile"] == f"{m.lower()}-{b}", got
                assert got["target"] == "supported" and got["allproc"] == "yes", got
                assert int(got["allproc_val"], 16) == 0xFFFFFE000B7F0940, got

    print("new build coverage tests passed (6 Supported aliases + 4 Experimental iPad mini pairs)")


if __name__ == "__main__":
    main()
