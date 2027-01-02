#!/usr/bin/env python3
"""Subtype 3 (A13 / H11) ANE carrier plan in target.m.

Legacy planes (235/236, write 91/92, link 0) keep the proven native H12 one-map
carrier with socket carrier enabled. Redirect planes (237/238, write 93/94,
link != 0) use the H12 one-map plan with the H13 read graph (planes 237/238),
which the template loader retargets to the live H12 subtype, so the native read
layout can resolve; the socket carrier is disabled so Cyanide uses ANE-direct
primitives. Upstream PR #64's
two-map zero_h18 attempt failed the socket setup ack-cache write on iPhone12,3 /
24A446. Hybrid geometry on subtype 3 and subtype 1 stay unsupported.
"""
import pathlib
import re
import subprocess
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[2]
KRW = ROOT / "Cyanide/terminus/sources/krw"
KASLR = ROOT / "Cyanide/terminus/sources/kaslr"

HARNESS = r'''
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/sysctl.h>

static const char *gMachine = "iPad12,1";
static int fake_sysctlbyname(const char *name, void *out, size_t *size,
                             void *newp, size_t newlen) {
    (void)newp; (void)newlen;
    const char *v = strcmp(name, "hw.machine") == 0 ? gMachine :
                    strcmp(name, "kern.osversion") == 0 ? "24A446" : NULL;
    if (!v) return -1;
    size_t need = strlen(v) + 1;
    if (out) { if (*size < need) return -1; memcpy(out, v, need); }
    *size = need;
    return 0;
}
#define sysctlbyname fake_sysctlbyname

#include "target.m"

static KRWKernelLayout make_layout(int kind) {
    KRWKernelLayout l;
    memset(&l, 0, sizeof(l));
    uint64_t base = 0xfffffff00700c000ULL;
    l.staticKernelBase = base;
    l.imageSize = 0x5000000;
    l.aneGeneration = KRWANEGenerationH11;
    l.scratchBase = base + 0x3d00000;
    l.scratchSize = 0x3000;
    l.traceRingBase = base + 0x3800000;
    l.traceRingCounter = l.traceRingBase + 0x18000;
    l.hostVMInfo64ControlBase = base + 0x3c00000;
    l.hostVMInfo64DataBase = base + 0x3c10000;
    l.hostVMInfo64Size = 0x1a0;
    l.bulkReadControlBase = l.hostVMInfo64ControlBase + 0xf0;
    l.bulkReadDataBase = base + 0x3c20000;
    l.bulkReadAckControlBase = l.hostVMInfo64ControlBase + 0x28;
    l.bulkReadAckDataBase = base + 0x3c30000;
    l.socketPIDHashDescriptor = base + 0x3e00000;
    l.socketApertureCountPointer = base + 0x3e01000;
    l.socketApertureTablePointer = base + 0x3e02000;
    l.socketDebug = base + 0x3e03000;
    if (kind == 0) { // legacy
        l.readPostObjectLinkOffset = 0;
        l.readSinkLowPlane = 235; l.readSinkHighPlane = 236;
        l.writeLowPlane = 91; l.writeHighPlane = 92;
    } else if (kind == 1) { // redirect (iPad 9 24A, iPhone A13 24A)
        l.readPostObjectLinkOffset = 0x2710;
        l.readSinkLowPlane = 237; l.readSinkHighPlane = 238;
        l.writeLowPlane = 93; l.writeHighPlane = 94;
    } else { // hybrid (must stay unsupported on subtype 3)
        l.readPostObjectLinkOffset = 0x2700;
        l.readSinkLowPlane = 235; l.readSinkHighPlane = 236;
        l.writeLowPlane = 93; l.writeHighPlane = 94;
    }
    return l;
}

static int check_plan(int kind, uint32_t sub, BOOL want_ok, BOOL want_sock, int line) {
    KRWKernelLayout l = make_layout(kind);
    KRWTarget t;
    NSString *err = nil;
    BOOL ok = KRWTargetConfigure(&l, sub, &t, &err);
    int bad = 0;
    if (ok != want_ok) { printf("FAIL line %d: ok=%d want=%d err=%s\n", line, ok, want_ok, err.UTF8String); return 1; }
    if (!ok) return 0;
    const char *wantRead = kind == 0 ? "read_h12_template" :
                           "read_h13_template";
    if (t.zeroMapCount != 1 || !t.transientZeroWrite || !t.cloneArchitecture ||
        strcmp(t.cloneArchitecture, "h12") != 0 ||
        t.readCarrierKind != KRWReadCarrierNative ||
        strcmp(t.readTemplate, wantRead) != 0 ||
        strcmp(t.zeroTemplate, "zero_h12_template") != 0) {
        printf("FAIL line %d: H12 one-map fields wrong (zeroMaps=%u arch=%s read=%s zero=%s)\n",
               line, t.zeroMapCount, t.cloneArchitecture ?: "nil", t.readTemplate, t.zeroTemplate);
        bad = 1;
    }
    if (t.socketCompatible != want_sock) {
        printf("FAIL line %d: socketCompatible=%d want=%d\n", line, t.socketCompatible, want_sock);
        bad = 1;
    }
    if (t.readSinkLowPlane != l.readSinkLowPlane || t.writeLowPlane != l.writeLowPlane ||
        t.readPostObjectLinkOffset != l.readPostObjectLinkOffset) {
        printf("FAIL line %d: layout planes not preserved in target\n", line);
        bad = 1;
    }
    return bad;
}

int main(void) {
    int bad = 0;
    // Subtype 3 legacy: H12 1-map + socket carrier allowed (unchanged).
    bad += check_plan(0, 3, YES, YES, __LINE__);
    // Subtype 3 redirect: same H12 1-map plan, socket carrier OFF -> ANE-direct.
    bad += check_plan(1, 3, YES, NO, __LINE__);
    // Subtype 3 hybrid and non-standard geometry: stay rejected.
    bad += check_plan(2, 3, NO, NO, __LINE__);
    // Subtype 1 (A12Z): still no carrier plan on any geometry.
    bad += check_plan(0, 1, NO, NO, __LINE__);
    bad += check_plan(1, 1, NO, NO, __LINE__);
    // Non-subtype-3 redirect socketCompatible is untouched (e.g. subtype 4 keeps socket option).
    KRWKernelLayout l = make_layout(1);
    KRWTarget t; NSString *err = nil;
    if (!KRWTargetConfigure(&l, 4, &t, &err) || !t.socketCompatible) {
        printf("FAIL: subtype 4 redirect socketCompatible unexpectedly changed\n");
        bad = 1;
    }
    if (bad) return 1;
    puts("a13 subtype 3 redirect/legacy/hybrid target.m checks passed");
    return 0;
}
'''


def main():
    with tempfile.TemporaryDirectory() as tmp:
        c = pathlib.Path(tmp) / "t.m"
        c.write_text(HARNESS)
        exe = str(pathlib.Path(tmp) / "t")
        subprocess.run([
            "clang", "-fobjc-arc", "-w",
            "-I", str(KRW), "-I", str(KASLR),
            str(c), str(KASLR / "kernel_layout.c"),
            "-framework", "Foundation", "-o", exe,
        ], check=True)
        subprocess.run([exe], check=True)

    # Allowlist must NOT promote iPad 9 to Supported; it stays Experimental-only.
    src = (ROOT / "Cyanide/kexploit/terminus_backend.m").read_text()
    gate = re.search(r"static bool TerminusCyanideOffsetsSupported\(.*?\n}\n", src, re.S).group(0)
    assert "iPad12" not in gate and "iPad8" not in gate


if __name__ == "__main__":
    main()
