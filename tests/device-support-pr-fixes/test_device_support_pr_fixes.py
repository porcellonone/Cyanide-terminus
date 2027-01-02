#!/usr/bin/env python3
"""Device-support fixes from Cyanide issues and upstream Terminus PRs.

- PR #63 (Revealer-team/Terminus): kernel_layout.c accepts pacibsp function
  starts, hybrid geometry (read 235/236, write 93/94, link 0x2600-0x2738) and
  the 12-word aperture signature fallback. target.m gives hybrid geometry an
  ANE plan for subtypes 10/11 using the generic one-map zero carrier with
  acceptsCompletedLoad, and mirrors that plan for subtype 5 on 24A5355q as a
  candidate (#334), now confirmed on hardware by that issue's A15 tester.
  The same candidate is extended to A14 subtype 4 (#433) and A16 subtype 6
  (#429) on the beta hybrid geometry. iPhone14,5 on 24A5380h derives redirect
  planes with link 0x2700, which must pass subtype 5's existing redirect plan.
- PR #65 / M1 wide-VA pointer canonicalization: socket preflight and live
  pointer access must treat every non-MTE device (device_has_mte() == false,
  i.e. all M1 iPads including iPad13,4-13,9 on 24A446) as canonical-only.
- Issue #107: iPad14,3 / 24B156 deterministically panicked 3/3 at the frozen
  host_statistics64 copyout on real hardware -> must not be Experimental-admitted.
"""
import json
import pathlib
import subprocess
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[2]
KRW = ROOT / "Cyanide/terminus/sources/krw"
KASLR = ROOT / "Cyanide/terminus/sources/kaslr"
PROFILES = ROOT / "tools/terminus/device_profiles"

HARNESS = r'''
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/sysctl.h>

static const char *gMachine = "iPhone18,3";
static int fake_sysctlbyname(const char *name, void *out, size_t *size,
                             void *newp, size_t newlen) {
    (void)newp; (void)newlen;
    const char *v = strcmp(name, "hw.machine") == 0 ? gMachine :
                    strcmp(name, "kern.osversion") == 0 ? "24A5370h" : NULL;
    if (!v) return -1;
    size_t need = strlen(v) + 1;
    if (out) {
        if (*size < need) return -1;
        memcpy(out, v, need);
    }
    *size = need;
    return 0;
}
#define sysctlbyname fake_sysctlbyname

#include "target.m"

static KRWKernelLayout make_layout(uint32_t gen, uint64_t base, int kind) {
    // kind: 0=legacy, 1=redirect(0x2710), 2=hybrid, 3=beta redirect with link 0x2700
    KRWKernelLayout l;
    memset(&l, 0, sizeof(l));
    l.staticKernelBase = base;
    l.imageSize = 0x5000000;
    l.aneGeneration = gen;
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
    if (kind == 0) {
        l.readPostObjectLinkOffset = 0;
        l.readSinkLowPlane = 235; l.readSinkHighPlane = 236;
        l.writeLowPlane = 91; l.writeHighPlane = 92;
    } else if (kind == 1) {
        l.readPostObjectLinkOffset = 0x2710;
        l.readSinkLowPlane = 237; l.readSinkHighPlane = 238;
        l.writeLowPlane = 93; l.writeHighPlane = 94;
    } else if (kind == 2) {
        l.readPostObjectLinkOffset = 0x2700;
        l.readSinkLowPlane = 235; l.readSinkHighPlane = 236;
        l.writeLowPlane = 93; l.writeHighPlane = 94;
    } else {
        l.readPostObjectLinkOffset = 0x2700;
        l.readSinkLowPlane = 237; l.readSinkHighPlane = 238;
        l.writeLowPlane = 93; l.writeHighPlane = 94;
    }
    return l;
}

static int plan_ok(const char *machine, uint32_t sub, uint32_t gen, int kind, KRWTarget *t) {
    gMachine = machine;
    KRWKernelLayout l = make_layout(gen, 0xfffffe000700c000ULL, kind);
    if (sub <= 6) l.staticKernelBase = 0xfffffff00700c000ULL; // keep ranges consistent below
    uint64_t shift = (sub <= 6 ? 0xfffffff00700c000ULL : 0xfffffe000700c000ULL) - l.staticKernelBase;
    // rebuild cleanly for 39-bit bases instead of shifting piecemeal:
    l = make_layout(gen, sub <= 6 ? 0xfffffff00700c000ULL : 0xfffffe000700c000ULL, kind);
    (void)shift;
    NSString *err = nil;
    BOOL ok = KRWTargetConfigure(&l, sub, t, &err);
    if (!ok) fprintf(stderr, "  rejected sub=%u kind=%d: %s\n", sub, kind, err.UTF8String);
    return ok ? 1 : 0;
}

int main(void) {
    KRWTarget t;
    int failures = 0;
#define CHECK(cond) do { if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, #cond); failures++; } } while (0)

    // 24A5370h iPhone18,1/iPhone18,3 subtype 10 hybrid geometry -> verified generic 1-map plan.
    memset(&t, 0, sizeof(t));
    CHECK(plan_ok("iPhone18,3", 10, 16, 2, &t) == 1);
    CHECK(t.zeroMapCount == 1 && t.transientZeroWrite && t.acceptsCompletedLoad);
    CHECK(t.readPostObjectLinkOffset == 0x2700);

    // Subtype 11 hybrid is allowed with the same plan.
    memset(&t, 0, sizeof(t));
    CHECK(plan_ok("iPhone18,1", 11, 16, 2, &t) == 1);
    CHECK(t.zeroMapCount == 1 && t.acceptsCompletedLoad);

    // Hybrid stays fail-closed on subtypes 3 and 7 (no confirmed plan).
    CHECK(plan_ok("iPhone12,1", 3, 11, 2, &t) == 0);
    CHECK(plan_ok("iPhone16,1", 7, 16, 2, &t) == 0);

    // A15 / 24A5355q beta hybrid: candidate generic one-map plan (#334).
    memset(&t, 0, sizeof(t));
    CHECK(plan_ok("iPhone14,5", 5, 11, 2, &t) == 1);
    CHECK(t.zeroMapCount == 1 && t.transientZeroWrite && t.acceptsCompletedLoad);
    CHECK(t.readPostObjectLinkOffset == 0x2700);

    // 24A5380h iPhone14,5 (issue #212) derived read 237/238, write 93/94, link 0x2700:
    // must pass subtype 5's existing redirect plan.
    memset(&t, 0, sizeof(t));
    CHECK(plan_ok("iPhone14,5", 5, 11, 3, &t) == 1);
    CHECK(t.zeroMapCount == 2);

    // A14 / 24A5355q beta hybrid (#433): candidate generic one-map plan,
    // retaining the H13 clone fallback for ANE error 57.
    memset(&t, 0, sizeof(t));
    CHECK(plan_ok("iPhone13,1", 4, 11, 2, &t) == 1);
    CHECK(t.zeroMapCount == 1 && t.transientZeroWrite &&
          t.acceptsCompletedLoad);
    CHECK(t.cloneArchitecture != NULL &&
          strcmp(t.cloneArchitecture, "h13") == 0);
    CHECK(t.cloneOnDirectFailure);

    // A16 / 24A5370h beta hybrid (#429): candidate generic one-map plan.
    memset(&t, 0, sizeof(t));
    CHECK(plan_ok("iPhone15,4", 6, 11, 2, &t) == 1);
    CHECK(t.zeroMapCount == 1 && t.transientZeroWrite &&
          t.acceptsCompletedLoad);

    // A13 24B119 legacy still selects its native one-map H12 carrier.
    memset(&t, 0, sizeof(t));
    CHECK(plan_ok("iPhone12,1", 3, 11, 0, &t) == 1);
    CHECK(t.zeroMapCount == 1 && t.cloneArchitecture != NULL &&
          strcmp(t.cloneArchitecture, "h12") == 0);

    // kernelUsesMTE (consumed by krw_socket.m SocketPreflightPointer) matches device_has_mte().
    CHECK(plan_ok("iPad13,4", 4, 11, 1, &t) == 1 && t.kernelUsesMTE == NO);
    CHECK(plan_ok("iPad13,6", 4, 11, 1, &t) == 1 && t.kernelUsesMTE == NO);
    CHECK(plan_ok("iPad13,16", 4, 11, 1, &t) == 1 && t.kernelUsesMTE == NO);
    CHECK(plan_ok("iPad13,17", 4, 11, 1, &t) == 1 && t.kernelUsesMTE == NO);
    CHECK(plan_ok("iPad16,1", 7, 16, 1, &t) == 1 && t.kernelUsesMTE == NO);
    CHECK(plan_ok("iPhone17,3", 9, 16, 1, &t) == 1 && t.kernelUsesMTE == NO);
    CHECK(plan_ok("iPad14,5", 5, 11, 1, &t) == 1 && t.kernelUsesMTE == YES);
    CHECK(plan_ok("iPhone18,3", 10, 16, 1, &t) == 1 && t.kernelUsesMTE == YES);
    CHECK(plan_ok("iPad17,1", 9, 16, 1, &t) == 1 && t.kernelUsesMTE == YES);

    if (failures) { printf("%d target checks failed\n", failures); return 1; }
    puts("target.m hybrid + kernelUsesMTE compiled checks passed");
    return 0;
}
'''


def compile_and_run_target_checks():
    with tempfile.TemporaryDirectory() as tmp:
        tmp = pathlib.Path(tmp)
        c = tmp / "t.m"
        c.write_text(HARNESS)
        subprocess.run([
            "clang", "-fobjc-arc", "-w",
            "-I", str(KRW), "-I", str(KASLR),
            str(c), str(KASLR / "kernel_layout.c"),
            "-framework", "Foundation", "-o", str(tmp / "t"),
        ], check=True)
        subprocess.run([str(tmp / "t")], check=True)


def check_sources_and_profile():
    kl = (KASLR / "kernel_layout.c").read_text()
    assert "0xd503237fu" in kl, "kernel_layout.c missing pacibsp function-start support"
    assert "0x2600" in kl and "0x2738" in kl, "kernel_layout.c missing hybrid link bounds"
    assert "readSinkLowPlane == 235" in kl and "writeLowPlane == 93" in kl

    w = (KRW / "krw_ane_write.m").read_text()
    assert w.count("_target.acceptsCompletedLoad") >= 4
    b = (KRW / "krw_bulk.m").read_text()
    assert "_target.zeroMapCount == 2 ||\n                _target.acceptsCompletedLoad" in b
    t = (KRW / "transport.m").read_text()
    assert "operation == KRWModelOperationZero" in t and "retryLimit" in t

    # RCKernelUsesMTE in live layout / RemoteCall must follow gKernelUsesMTE (device_has_mte()),
    # not partial target-enum lists, and must not read hw.machine in rc_layout.m.
    rc_src = (KRW / "rc_layout.m").read_text()
    assert "hw.machine" not in rc_src and "kern.osversion" not in rc_src
    for name in ("rc_layout.m", "duo_milestone.m"):
        src = (KRW / name).read_text()
        start = src.index("static BOOL RCKernelUsesMTE(")
        body = src[start:src.index("\n}\n", start)]
        assert "gKernelUsesMTE" in body, name
        assert "KRWDuoRemoteCallTarget" not in body, f"{name} still keys MTE on target enum"

    # Issue #107: proven deterministic panic pair is not Experimental-admitted.
    p = json.loads((PROFILES / "ipad14,3-24b156.json").read_text())
    assert p["terminus_plan"]["plan_supported"] is False
    manifest = (KRW / "kernel_manifest.h").read_text()
    row = next(l for l in manifest.splitlines() if '"ipad14,3-24B156"' in l)
    import re
    m = re.search(r'", (\d+), (\d+), (\d+), (\d+) \}', row)
    assert m, row
    # subtype, imported, plan, supported
    assert int(m.group(3)) == 2, row


def main():
    check_sources_and_profile()
    compile_and_run_target_checks()
    print("device support PR/issue regression checks ok")


if __name__ == "__main__":
    main()
