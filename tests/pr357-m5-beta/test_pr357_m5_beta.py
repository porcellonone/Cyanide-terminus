#!/usr/bin/env python3
"""iPad17,3 / 24A5390f (iPadOS 27.0 beta 4) support from Cyanide PR #357.

Every address in tools/terminus/device_profiles/ipad17,3-24a5390f.json was
re-derived from the exact Apple kernelcache (sha256 5875f3d5...33add) via
krw_kernel_layout_resolve, allproc and pid_hash_descriptor via XPF and
rcfinder, and the offsets block fields match the on-device-verified M5
24B156 block. The PR also hardens KRWFindUniqueCaller against recursive
self-calls and restores bulk pre-prime pointers via write64ExactAtAddress.
"""
import json
import pathlib
import re
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
KRW = ROOT / "Cyanide/terminus/sources/krw"
KASLR = ROOT / "Cyanide/terminus/sources/kaslr"
KEX = ROOT / "Cyanide/kexploit"

CALLER_HARNESS = r'''
#include <stdio.h>
#include <string.h>
#include "kernel_layout.c"

static uint32_t make_bl(uint64_t pc, uint64_t target) {
    return 0x94000000u | (uint32_t)(((int64_t)(target - pc) >> 2) & 0x3ffffff);
}

int main(void) {
    uint8_t code[0x400];
    memset(code, 0, sizeof(code));
    const uint64_t vmaddr = 0xfffffe0007004000ULL;
    const uint32_t bti = 0xd503245fu, ret = 0xd65f03c0u;
    int failures = 0;
#define CHECK(c) do { if (!(c)) { printf("FAIL %d: %s\n", __LINE__, #c); failures++; } } while (0)

    // Layout 1: target at 0x100 calls itself (0x104) before external caller at 0x200.
    memcpy(code + 0x100, &bti, 4);
    uint32_t ins = make_bl(vmaddr + 0x104, vmaddr + 0x100);
    memcpy(code + 0x104, &ins, 4);
    memcpy(code + 0x108, &ret, 4);
    memcpy(code + 0x200, &bti, 4);
    ins = make_bl(vmaddr + 0x204, vmaddr + 0x100);
    memcpy(code + 0x204, &ins, 4);
    memcpy(code + 0x208, &ret, 4);
    size_t caller = 0;
    CHECK(KRWFindUniqueCaller(code, sizeof(code), vmaddr, vmaddr + 0x100, &caller));
    CHECK(caller == 0x200);

    // Layout 2: external caller before target, self-call after external call.
    memset(code, 0, sizeof(code));
    memcpy(code + 0x100, &bti, 4);
    ins = make_bl(vmaddr + 0x104, vmaddr + 0x200);
    memcpy(code + 0x104, &ins, 4);
    memcpy(code + 0x108, &ret, 4);
    memcpy(code + 0x200, &bti, 4);
    ins = make_bl(vmaddr + 0x204, vmaddr + 0x200);
    memcpy(code + 0x204, &ins, 4);
    memcpy(code + 0x208, &ret, 4);
    caller = 0;
    CHECK(KRWFindUniqueCaller(code, sizeof(code), vmaddr, vmaddr + 0x200, &caller));
    CHECK(caller == 0x100);

    // Layout 3: two distinct external callers must still be rejected as ambiguous.
    memcpy(code + 0x300, &bti, 4);
    ins = make_bl(vmaddr + 0x304, vmaddr + 0x200);
    memcpy(code + 0x304, &ins, 4);
    memcpy(code + 0x308, &ret, 4);
    CHECK(!KRWFindUniqueCaller(code, sizeof(code), vmaddr, vmaddr + 0x200, &caller));

    // Layout 4: target outside the code range must fail cleanly (no underflow).
    CHECK(!KRWFindUniqueCaller(code, sizeof(code), vmaddr, vmaddr - 0x1000, &caller));
    CHECK(!KRWFindUniqueCaller(code, sizeof(code), vmaddr, vmaddr + sizeof(code), &caller));

    if (failures) return 1;
    puts("KRWFindUniqueCaller recursion checks passed");
    return 0;
}
'''

TARGET_HARNESS = r'''
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/sysctl.h>

static const char *gMachine = "iPad17,3";
static const char *gBuild = "24A5390f";
static int fake_sysctlbyname(const char *name, void *out, size_t *size,
                             void *newp, size_t newlen) {
    (void)newp; (void)newlen;
    const char *v = strcmp(name, "hw.machine") == 0 ? gMachine :
                    strcmp(name, "kern.osversion") == 0 ? gBuild : NULL;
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

static KRWKernelLayout make_redirect_layout(void) {
    KRWKernelLayout l;
    memset(&l, 0, sizeof(l));
    l.staticKernelBase = 0xfffffe000700c000ULL;
    l.imageSize = 0x4bc8000;
    l.aneGeneration = 16;
    l.scratchBase = l.staticKernelBase + 0x4b98810ULL;
    l.scratchSize = 0x3000;
    l.traceRingBase = l.staticKernelBase + 0x4b83810ULL;
    l.traceRingCounter = l.staticKernelBase + 0x4b9b810ULL;
    l.hostVMInfo64ControlBase = l.staticKernelBase + 0x48b8168ULL;
    l.hostVMInfo64DataBase = l.staticKernelBase + 0x49b9030ULL;
    l.hostVMInfo64Size = 0x1a0;
    l.bulkReadControlBase = l.staticKernelBase + 0x48b8258ULL;
    l.bulkReadDataBase = l.staticKernelBase + 0x49b92ccULL;
    l.bulkReadAckControlBase = l.staticKernelBase + 0x48b8190ULL;
    l.bulkReadAckDataBase = l.staticKernelBase + 0x49b91d0ULL;
    l.socketPIDHashDescriptor = l.staticKernelBase + 0x49f7668ULL;
    l.socketApertureCountPointer = l.staticKernelBase + 0x0ef03b0ULL;
    l.socketApertureTablePointer = l.staticKernelBase + 0x0ef03b8ULL;
    l.socketDebug = l.staticKernelBase + 0x4940f38ULL;
    l.readPostObjectLinkOffset = 0x2700;
    l.readSinkLowPlane = 237; l.readSinkHighPlane = 238;
    l.writeLowPlane = 93; l.writeHighPlane = 94;
    return l;
}

int main(void) {
    int failures = 0;
#define CHECK(c) do { if (!(c)) { printf("FAIL %d: %s\n", __LINE__, #c); failures++; } } while (0)
    KRWKernelLayout l = make_redirect_layout();
    KRWTarget t;
    NSString *err = nil;

    // iPad17,3 on 24A5390f: generic one-map zero + acceptsCompletedLoad.
    gMachine = "iPad17,3"; gBuild = "24A5390f";
    memset(&t, 0, sizeof(t)); err = nil;
    CHECK(KRWTargetConfigure(&l, 9, &t, &err));
    CHECK(t.zeroMapCount == 1 && t.acceptsCompletedLoad && t.transientZeroWrite);

    // Same machine on another build keeps the verified two-map zero_h18 plan.
    gMachine = "iPad17,3"; gBuild = "24B156";
    memset(&t, 0, sizeof(t)); err = nil;
    CHECK(KRWTargetConfigure(&l, 9, &t, &err));
    CHECK(t.zeroMapCount == 2 && !t.acceptsCompletedLoad);

    // Other subtype-9 machines on 24A5390f also get one-map zero (issue #409).
    gMachine = "iPhone17,1"; gBuild = "24A5390f";
    memset(&t, 0, sizeof(t)); err = nil;
    CHECK(KRWTargetConfigure(&l, 9, &t, &err));
    CHECK(t.zeroMapCount == 1 && t.acceptsCompletedLoad && t.transientZeroWrite);

    gMachine = "iPad17,1"; gBuild = "24A5390f";
    memset(&t, 0, sizeof(t)); err = nil;
    CHECK(KRWTargetConfigure(&l, 9, &t, &err));
    CHECK(t.zeroMapCount == 1 && t.acceptsCompletedLoad);

    // Subset match must not trigger the rule: 24A5390 is a different build.
    gMachine = "iPhone17,1"; gBuild = "24A5390";
    memset(&t, 0, sizeof(t)); err = nil;
    CHECK(KRWTargetConfigure(&l, 9, &t, &err));
    CHECK(t.zeroMapCount == 2 && !t.acceptsCompletedLoad);

    // Subtype 5 on SE 3 (issue #371) also gets one-map zero on 24A5390f,
    // and keeps two-map on non-beta 24A446.
    l.aneGeneration = KRWANEGenerationH11;
    gMachine = "iPhone14,6"; gBuild = "24A5390f";
    memset(&t, 0, sizeof(t)); err = nil;
    CHECK(KRWTargetConfigure(&l, 5, &t, &err));
    CHECK(t.zeroMapCount == 1 && t.acceptsCompletedLoad && t.transientZeroWrite);

    gMachine = "iPhone14,6"; gBuild = "24A446";
    memset(&t, 0, sizeof(t)); err = nil;
    CHECK(KRWTargetConfigure(&l, 5, &t, &err));
    CHECK(t.zeroMapCount == 2 && !t.acceptsCompletedLoad);
    l.aneGeneration = KRWANEGenerationH16;

    if (failures) return 1;
    puts("target.m iPad17,3 beta plan checks passed");
    return 0;
}
'''


class PR357Tests(unittest.TestCase):
    def test_caller_recursion_compiled(self):
        with tempfile.TemporaryDirectory() as tmp:
            c = pathlib.Path(tmp, "caller.c")
            c.write_text(CALLER_HARNESS)
            exe = pathlib.Path(tmp, "caller")
            subprocess.run([
                "clang", "-O2", "-w", "-I", str(KASLR),
                str(c), "-o", str(exe),
            ], check=True)
            subprocess.run([str(exe)], check=True)

    def test_subtype9_target_plan_compiled(self):
        with tempfile.TemporaryDirectory() as tmp:
            m = pathlib.Path(tmp, "t.m")
            m.write_text(TARGET_HARNESS)
            exe = pathlib.Path(tmp, "t")
            subprocess.run([
                "clang", "-fobjc-arc", "-w",
                "-I", str(KRW), "-I", str(KASLR),
                str(m), str(KASLR / "kernel_layout.c"),
                "-framework", "Foundation", "-o", str(exe),
            ], check=True)
            subprocess.run([str(exe)], check=True)

    def test_profile_manifest_offsets_and_admission(self):
        profile = json.loads(
            (ROOT / "tools/terminus/device_profiles/ipad17,3-24a5390f.json").read_text()
        )
        self.assertEqual(profile["machine"], "iPad17,3")
        self.assertEqual(profile["build"], "24A5390f")
        self.assertEqual(
            profile["kernel_sha256"],
            "5875f3d5445ba7558dedd1400e7b62df6a6ea40aa63b37f664c59d0688533add",
        )
        self.assertEqual(profile["evidence"]["hwx_cpu_subtype"], 9)
        self.assertTrue(profile["terminus_plan"]["plan_supported"])
        self.assertEqual(profile["remotecall"], "KRWDuoRemoteCallTarget24A5390fIPad17_3")

        manifest = (KRW / "kernel_manifest.h").read_text()
        self.assertIn('"ipad17,3-24A5390f", "iPad17,3", "24A5390f", "5875f3d5', manifest)
        target_profile = (KRW / "target_profile.m").read_text()
        self.assertIn('.identifier = "ipad17,3-24A5390f", .machine = "iPad17,3", .build = "24A5390f"', target_profile)

        hdr = (KRW / "offsets_24a94425.h").read_text()
        self.assertIn("KRWDuoRemoteCallTarget24A5390fIPad17_3,", hdr)
        self.assertIn('KRWDuoSystemValueEquals("hw.machine", "iPad17,3") &&\n                   KRWDuoOffsetsBuildEquals("24A5390f")', hdr)
        idx = hdr.index("if (target == KRWDuoRemoteCallTarget24A5390fIPad17_3)")
        block = hdr[idx:idx + 3000]
        for needle in (
            "0xfffffe000b94d100",  # allproc (XPF + rcfinder 10/10)
            "0xfffffe000ba03668",  # pid_hash_descriptor (11/11 + layout socketPIDHashDescriptor)
            "offsets.thread_t_tro = 0x420",
            "offsets.thread_task_threads = 0x410",
            "offsets.thread_control_port = 0x458",
            "offsets.thread_mach_exc_os_reason = 0x3c0",
            "offsets.thread_mach_exc_code = 0x3c8",
            "offsets.thread_size = 0x5e0",
            "offsets.thread_zone_element_size = 0x7e0",
        ):
            self.assertIn(needle, block)

        import sys
        sys.path.insert(0, str(ROOT / "tools/terminus"))
        import gen_support_matrix as gsm
        with tempfile.TemporaryDirectory() as tmp:
            exe = gsm.build_harness(tmp)
            r = profile["machine"], profile["build"], "27.0", "0x1D5A87E8"
            out = subprocess.run([exe, *r], check=True, capture_output=True, text=True).stdout
            self.assertFalse(out.strip().endswith("blocked"), out)
            self.assertIn("files_only=0x0", out)
            # Cyanide's offsets.m also resolves via KRWDuoRemoteCallOffsetsForCurrentTarget:
            self.assertIn("off_thread_t_tro=0x420", out)
            self.assertIn("off_thread_task_threads_next=0x410", out)
            self.assertIn("off_thread_mach_exc_info_code=0x3c8", out)

        matrix = (ROOT / "SUPPORT-MATRIX.md").read_text()
        supported_beta = [
            line for line in matrix.splitlines()
            if line.startswith("| `24A5390f` | Supported |")
        ]
        self.assertEqual(len(supported_beta), 1)
        self.assertIn("iPad15,3", supported_beta[0])
        self.assertIn("iPad17,3", supported_beta[0])


if __name__ == "__main__":
    unittest.main()
