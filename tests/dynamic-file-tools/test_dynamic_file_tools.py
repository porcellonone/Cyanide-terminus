#!/usr/bin/env python3
"""Phase 1 dynamic file-tools admission + A14 subtype 4 clone-on-failure fallback.

Dynamic tier never enables tweaks or a SpringBoard session: it only admits
kernel access and file tools (terminus_backend_file_tools_only() == YES), where
kernel_layout.c derives layout from the exact kernelcache and target.m fails
closed before ANE when subtype/geometry has no plan.
"""
import pathlib
import subprocess
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
KEX = ROOT / "Cyanide/kexploit"
KRW = ROOT / "Cyanide/terminus/sources/krw"
KASLR = ROOT / "Cyanide/terminus/sources/kaslr"

sys.path.insert(0, str(ROOT / "tools/terminus"))
import gen_support_matrix as gsm  # noqa: E402


TARGET_HARNESS = r'''
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/sysctl.h>

static const char *gMachine = "iPhone13,1";
static const char *gBuild = "24B156";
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

static KRWKernelLayout make_layout(uint64_t base, int kind) {
    // kind 0 = legacy (235/236, write 91/92, link 0), kind 1 = redirect (237/238, write 93/94, link 0x2710)
    KRWKernelLayout l;
    memset(&l, 0, sizeof(l));
    l.staticKernelBase = base;
    l.imageSize = 0x4000000;
    l.aneGeneration = KRWANEGenerationH11;
    l.scratchBase = l.staticKernelBase + 0x3b00000ULL;
    l.scratchSize = 0x3000;
    l.traceRingBase = l.staticKernelBase + 0x3800000ULL;
    l.traceRingCounter = l.traceRingBase + 0x18000;
    l.hostVMInfo64ControlBase = l.staticKernelBase + 0x3c00000ULL;
    l.hostVMInfo64DataBase = l.staticKernelBase + 0x3c10000ULL;
    l.hostVMInfo64Size = 0x1a0;
    l.bulkReadControlBase = l.hostVMInfo64ControlBase + 0xf0;
    l.bulkReadDataBase = l.staticKernelBase + 0x3c20000ULL;
    l.bulkReadAckControlBase = l.hostVMInfo64ControlBase + 0x28;
    l.bulkReadAckDataBase = l.staticKernelBase + 0x3c30000ULL;
    l.socketPIDHashDescriptor = l.staticKernelBase + 0x3e00000ULL;
    l.socketApertureCountPointer = l.staticKernelBase + 0x3e01000ULL;
    l.socketApertureTablePointer = l.staticKernelBase + 0x3e02000ULL;
    l.socketDebug = l.staticKernelBase + 0x3e03000ULL;
    if (kind == 0) {
        l.readPostObjectLinkOffset = 0;
        l.readSinkLowPlane = 235; l.readSinkHighPlane = 236;
        l.writeLowPlane = 91; l.writeHighPlane = 92;
    } else {
        l.readPostObjectLinkOffset = 0x2710;
        l.readSinkLowPlane = 237; l.readSinkHighPlane = 238;
        l.writeLowPlane = 93; l.writeHighPlane = 94;
    }
    return l;
}

int main(void) {
    int failures = 0;
#define CHECK(c) do { if (!(c)) { printf("FAIL %d: %s\n", __LINE__, #c); failures++; } } while (0)
    KRWTarget t;
    NSString *err = nil;

    // Non-M1 A14 legacy (iPhone13,1 on 24B156): direct-first with H13 clone fallback.
    gMachine = "iPhone13,1"; gBuild = "24B156";
    KRWKernelLayout legacy = make_layout(0xfffffff00700c000ULL, 0);
    memset(&t, 0, sizeof(t)); err = nil;
    CHECK(KRWTargetConfigure(&legacy, 4, &t, &err));
    CHECK(t.cloneArchitecture && strcmp(t.cloneArchitecture, "h13") == 0);
    CHECK(t.cloneOnDirectFailure == YES);
    CHECK(t.zeroMapCount == 2 && t.transientZeroWrite);
    CHECK(!t.cloneUsesLegacyMPSDialect && !t.traceCarrierLifetime);

    // Non-M1 A14 redirect keeps clone-always (no change to existing behavior).
    KRWKernelLayout redirect = make_layout(0xfffffff00700c000ULL, 1);
    memset(&t, 0, sizeof(t)); err = nil;
    CHECK(KRWTargetConfigure(&redirect, 4, &t, &err));
    CHECK(t.cloneArchitecture && strcmp(t.cloneArchitecture, "h13") == 0);
    CHECK(t.cloneOnDirectFailure == NO);

    // M1 iPad branch keeps its exact settings (M1 requires redirect geometry).
    gMachine = "iPad13,17"; gBuild = "24A446";
    KRWKernelLayout m1 = make_layout(0xfffffe000700c000ULL, 1);
    memset(&t, 0, sizeof(t)); err = nil;
    CHECK(KRWTargetConfigure(&m1, 4, &t, &err));
    CHECK(t.cloneArchitecture && strcmp(t.cloneArchitecture, "h13") == 0);
    CHECK(t.cloneOnDirectFailure == YES && t.cloneUsesLegacyMPSDialect == YES &&
          t.traceCarrierLifetime == YES);

    if (failures) return 1;
    puts("target.m A14 clone-on-failure checks passed");
    return 0;
}
'''


class DynamicFileToolsTests(unittest.TestCase):
    def test_a14_clone_fallback_compiled(self):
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

    def test_pure_predicate_exhaustive_over_manifest(self):
        # Call TerminusDynamicFileToolsOnly directly (pure function of machine/build)
        # and cross-check against the rules over all 897 profile rows plus
        # synthetic beta and bogus build strings.
        src = (KEX / "terminus_backend.m").read_text()
        start = src.index("static bool TerminusIsA13Machine(")
        gate = src.index("static bool TerminusCyanideOffsetsSupported(")
        end = src.index("\n}\n", gate) + 3
        span = src[start:end]
        harness = (
            '#import <Foundation/Foundation.h>\n'
            '#include <ctype.h>\n#include <stdlib.h>\n#include <string.h>\n'
            '#import "os_version_gate.h"\n'
            '#import "terminus_beta_build.h"\n'
            '#import "build_alias.h"\n'
            '#import "kernel_manifest.h"\n' + span + r'''
int main(int argc, char **argv) {
    @autoreleasepool {
        for (int i = 1; i + 1 < argc; i += 2)
            printf("%s %s %d\n", argv[i], argv[i+1],
                   TerminusDynamicFileToolsOnly(@(argv[i]), @(argv[i+1])));
    }
    return 0;
}
''')
        with tempfile.TemporaryDirectory() as tmp:
            mfile = pathlib.Path(tmp, "p.m")
            mfile.write_text(harness)
            exe = pathlib.Path(tmp, "p")
            subprocess.run(["clang", "-fobjc-arc", "-w", "-framework", "Foundation",
                            "-I", str(KEX), "-I", str(KRW), str(mfile), "-o", str(exe)], check=True)
            rows = gsm.load()
            pairs = [(r["machine"], r["build"]) for r in rows]
            pairs += [
                ("iPad16,1", "24A5390f"), ("iPad8,9", "24A5390f"), ("iPad14,3", "24B156"),
                ("iPad11,1", "24A446"), ("iPad11,2", "24A5370h"),
                ("iPhone11,8", "24A5390f"), ("iPhone12,3", "24B120"), ("", "24A5390f"),
                ("iPad17,9", "24B5099f"), ("iPad17,9", "24A446"),
                ("iPhone17,1", "24C9999"),
            ]
            out = subprocess.run([str(exe), *[x for p in pairs for x in p]],
                                 check=True, capture_output=True, text=True).stdout
            results = {}
            for line in out.splitlines():
                m, b, v = line.rsplit(" ", 2)
                results[(m, b)] = int(v)

            for r in rows:
                m, b = r["machine"], r["build"]
                got = results[(m, b)]
                if (m == "iPad14,3" and b == "24B156") or (m.startswith("iPad8,")):
                    self.assertEqual(got, 0, (m, b))
                if not r["beta"] and r["plan"] == 1:
                    self.assertEqual(got, 0, ("non-beta plan 1 row", m, b))
                # The imported A13 redirect profiles still say plan 2 even
                # though target.m now supports subtype-3 redirect. They may
                # attempt the live path; the target and live proof gate them.
                if (not r["beta"] and r["plan"] == 2 and
                        m not in ("iPhone12,1", "iPhone12,3", "iPhone12,5", "iPhone12,8")):
                    self.assertEqual(got, 0, ("non-beta plan 2 row", m, b))
                if (not r["beta"] and r["plan"] == 2 and
                        m in ("iPhone12,1", "iPhone12,3", "iPhone12,5", "iPhone12,8")):
                    self.assertEqual(got, 1, ("A13 plan 2 redirect row", m, b))

            self.assertEqual(results[("iPad16,1", "24A5390f")], 1)
            self.assertEqual(results[("iPad17,9", "24B5099f")], 1)
            # Unlisted non-beta builds with no manifest row are now admitted
            # dynamically: kernelcache identity and target.m ANE plan fail
            # closed, and tweaks still need the on-device live proof.
            self.assertEqual(results[("iPad17,9", "24A446")], 1)
            self.assertEqual(results[("iPhone17,1", "24C9999")], 1)
            self.assertEqual(results[("iPad8,9", "24A5390f")], 0)
            self.assertEqual(results[("iPad11,1", "24A446")], 0)
            self.assertEqual(results[("iPad11,2", "24A5370h")], 0)
            self.assertEqual(results[("iPhone11,8", "24A5390f")], 0)

    def test_admission_matrix_states(self):
        with tempfile.TemporaryDirectory() as tmp:
            exe = gsm.build_harness(tmp)

            def state(machine, build, ios="27.0", family="0x1B588BB3"):
                out = subprocess.run([exe, machine, build, ios, family],
                                     check=True, capture_output=True, text=True).stdout
                if out.strip().endswith("blocked"):
                    return "blocked"
                return "files_only" if "files_only=0x1" in out else "full"

            self.assertEqual(state("iPad16,1", "24A5390f", "27.0"), "files_only")
            self.assertEqual(state("iPad8,9", "24A5390f", "27.0"), "blocked")
            self.assertEqual(state("iPad11,1", "24A446", "27.0"), "blocked")
            self.assertEqual(state("iPad14,3", "24B156", "27.2.1"), "blocked")
            self.assertEqual(state("iPhone18,3", "24C5037i", "27.3"), "blocked")
            self.assertEqual(state("iPhone11,8", "24A5390f", "27.0"), "blocked")
            self.assertEqual(state("iPhone12,3", "24A435", "27.0"), "files_only")
            self.assertEqual(state("iPhone14,2", "24B156", "27.2.1"), "full")
            self.assertEqual(state("iPad17,3", "24A5390f", "27.0"), "full")

    def test_generators_and_source_wiring(self):
        for script in ("gen_kernel_manifest.py", "gen_support_matrix.py"):
            subprocess.run(["python3", str(ROOT / "tools/terminus" / script), "--check"],
                           cwd=ROOT, check=True)
        backend = (KEX / "terminus_backend.m").read_text()
        self.assertIn("!terminus_backend_file_tools_only();", backend)
        prober = (KEX / "terminus_prober.m").read_text()
        self.assertIn("dynamic (layout-derived)", prober)
        self.assertIn("dynamic: files only", prober)


if __name__ == "__main__":
    unittest.main()
