#!/usr/bin/env python3
"""Beta 12 high-confidence fixes:

1. Guard snapshot preconditions on exact socket carriers (#28, #317):
   RCGuardPrepareSnapshot relaxes non-monotonic preconditions only on exact
   writes and restores quiescent zeros there; max-store carriers stay strict.
2. QuickLoader and RepoTweaks report scripts that called the unavailable iOS 27
   dz_zero_system_file_page bridge as failed instead of "All requested changes
   finished" (#345).
"""
import pathlib
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
CY = ROOT / "Cyanide"

GUARD_HARNESS = r'''
#include <stdio.h>
#include <stdint.h>
typedef unsigned char BOOL;
#define YES 1
#define NO 0
HELPER
static int check(int cond, const char *what) {
    if (!cond) { printf("FAIL: %s\n", what); return 1; }
    return 0;
}
int main(void) {
    int failures = 0;
    uint64_t info = 0, code = 0;
    BOOL mono = NO;

    // Non-socket max-store carrier, monotonic: allowed, restores originals.
    if (!RCGuardPrepareSnapshot(NO, 1, 2, 23, UINT64_C(0x600000010000f503),
                                &info, &code, &mono)) return 10;
    failures += check(mono && info == 1 && code == 2,
                      "non-socket monotonic keeps exact original restore");

    // Non-socket max-store carrier, non-monotonic: fails closed (NO).
    info = 7; code = 9; mono = YES;
    failures += check(!RCGuardPrepareSnapshot(NO,
                                UINT64_C(0x0000000c00000017),
                                UINT64_C(0x6000000200000000), 23,
                                UINT64_C(0x600000010000f503),
                                &info, &code, &mono) && !mono,
                      "non-socket non-monotonic must fail closed");

    // Socket exact carrier, stale non-monotonic mach_exc_info from prior run:
    // allowed, restores kernel-quiescent zero so future guards can queue.
    info = 7; code = 9; mono = NO;
    failures += check(RCGuardPrepareSnapshot(YES,
                                UINT64_C(0x0000000c00000017),
                                UINT64_C(0x6000000200000000), 23,
                                UINT64_C(0x600000010000f503),
                                &info, &code, &mono) &&
                      !mono && info == 0 && code == 0,
                      "socket non-monotonic accepted with zero restore");

    // Socket exact carrier, fresh monotonic snapshot: allowed, also restores 0.
    info = 7; code = 9; mono = NO;
    failures += check(RCGuardPrepareSnapshot(YES, 1, 2, 23,
                                UINT64_C(0x600000010000f503),
                                &info, &code, &mono) &&
                      mono && info == 0 && code == 0,
                      "socket monotonic restores zero");

    // NULL optional out-pointers must be safe.
    failures += check(RCGuardPrepareSnapshot(YES, 100, 100, 1, 1, 0, 0, 0),
                      "NULL out-pointers safe");
    return failures ? 1 : 0;
}
'''


class Beta12GuardAndPageZeroTests(unittest.TestCase):
    def test_guard_prepare_snapshot_compiled(self):
        duo = (CY / "terminus/sources/krw/duo_milestone.m").read_text()
        start = duo.index("static BOOL RCGuardPrepareSnapshot(")
        end = duo.index("\n}\n", start) + 3
        helper = duo[start:end]
        with tempfile.TemporaryDirectory() as tmp:
            src = pathlib.Path(tmp, "guard.c")
            src.write_text(GUARD_HARNESS.replace("HELPER", helper))
            exe = pathlib.Path(tmp, "guard")
            subprocess.run(["clang", "-Wall", "-Werror", str(src), "-o", str(exe)],
                           check=True)
            subprocess.run([str(exe)], check=True)

    def test_guard_call_sites_and_restore_wiring(self):
        duo = (CY / "terminus/sources/krw/duo_milestone.m").read_text()
        # Definition + 2 call sites (RCAacquireTargetTaskPort, RCRunDuoRemoteCall).
        self.assertEqual(duo.count("RCGuardPrepareSnapshot("), 3)
        self.assertEqual(duo.count("exactGuardWrites = krw_uses_socket_carrier();"), 2)
        # Both post-wake struct restore values use restoreMachInfo/restoreCode.
        self.assertEqual(duo.count(".restoreValue = { restoreMachInfo, restoreCode }"), 1)
        self.assertEqual(duo.count("restoreMachInfo, restoreCode,\n        },"), 1)
        # Both cleanup paths restore via RCWrite64(restore*).
        self.assertEqual(duo.count("RCWrite64(machInfoAddress, restoreMachInfo, NULL,"), 2)
        self.assertEqual(duo.count("RCWrite64(codeAddress, restoreCode, NULL,"), 2)
        # The old unconditioned monotonic reject is gone.
        self.assertNotIn("machInfo <= originalMachInfo || guardCode <= originalCode", duo)

    def test_24a5390f_zero_rule_order_and_scope(self):
        target = (CY / "terminus/sources/krw/target.m").read_text()
        rule = target.index('strcmp(osBuild, "24A5390f") == 0')
        zero_check = target.index("if (configured.zeroMapCount == 2) {", target.index("if (configured.zeroMapCount == 0)"))
        plane_assign = target.index("configured.exactCallerProcedureLowPlane =")
        templates_call = target.index("KRWUseTemplates(&configured, read, zero);")
        self.assertLess(zero_check, rule)
        self.assertLess(rule, plane_assign)
        self.assertLess(plane_assign, templates_call)
        self.assertIn("configured.acceptsCompletedLoad = YES;\n            zero = &kZeroGeneric;", target[zero_check:plane_assign])

    def test_dynamic_review_fixes_capability_demotion_and_a13(self):
        backend = (CY / "kexploit/terminus_backend.m").read_text()
        duo = (CY / "terminus/sources/krw/duo_milestone.m").read_text()
        layout = (CY / "terminus/sources/krw/rc_layout.m").read_text()

        def body(src, head):
            i = src.index(head)
            j = src.index("\n}\n", i) + 3
            return src[i:j]

        # A: pre-KRW capability predicates do not depend on in-process Effective().
        cap = body(backend, "bool terminus_backend_dynamic_tweaks_promoted(void)")
        self.assertNotIn("KRWDuoRemoteCallOffsetsEffective()", cap)
        mile = body(duo, "BOOL krw_duo_remotecall_milestone_is_supported(void)")
        self.assertNotIn("KRWDuoRemoteCallOffsetsEffective()", mile)
        # Session entry still fails closed before spawning general-session thread.
        gs = body(duo, "BOOL krw_duo_general_session_start_for_process(")
        self.assertLess(gs.index("if (!KRWDuoRemoteCallOffsetsEffective())"),
                        gs.index("gRCDuoGeneral.threadStarted = YES;"))

        # B: layout-only arm errors counted; transient codes excluded; demote at 3.
        self.assertIn("TerminusDynamicIsLayoutArmError(errorCode)", backend)
        self.assertIn("if (fails >= 3)", backend)
        self.assertIn("TerminusDemoteDynamicTweaks(m, b);", backend)
        self.assertIn("if (!injectionPatched && operationError) {", duo)
        self.assertIn("terminus_backend_note_dynamic_session_success();", duo)
        pure = body(backend, "bool TerminusDynamicIsLayoutArmError(int errorCode)")
        harness = ("#include <stdbool.h>\n" + pure + "\n"
                   "int main(void) {\n"
                   "  int bad[] = {59,60,64,66,67,109};\n"
                   "  int transient[] = {0,68,69,72,73,190,192,193};\n"
                   "  for (unsigned i=0;i<sizeof(bad)/sizeof(bad[0]);i++) if (!TerminusDynamicIsLayoutArmError(bad[i])) return 1;\n"
                   "  for (unsigned i=0;i<sizeof(transient)/sizeof(transient[0]);i++) if (TerminusDynamicIsLayoutArmError(transient[i])) return 2;\n"
                   "  return 0;\n}\n")
        with tempfile.TemporaryDirectory() as tmp:
            c = pathlib.Path(tmp, "armerr.c")
            c.write_text(harness)
            exe = pathlib.Path(tmp, "armerr")
            subprocess.run(["clang", "-Wall", "-Werror", str(c), "-o", str(exe)], check=True)
            subprocess.run([str(exe)], check=True)

        # C: A13 upcb/contextData stay on the 39-bit convention after offsets_init().
        a13_block = backend[backend.index("if (TerminusIsA13Machine(dynMachine)) {"):]
        a13_block = a13_block[:a13_block.index('printf("[TERMINUS] live A13 layout not promoted')]
        self.assertIn("off_thread_machine_contextdata = 0x108;", a13_block)
        self.assertIn("off_thread_machine_upcb = 0x110;", a13_block)

        # Slide scan widened and still fail-closed on non-unique matches.
        slide_fn = body(layout, "static BOOL RCResolveSharedCacheSlide(")
        self.assertIn("RCSlideScanStart = 0x480, RCSlideScanEnd = 0x880", slide_fn)
        self.assertIn("if (matches != 1)", slide_fn)

    def test_page_zero_bridge_marks_script_failed(self):
        ql = (CY / "tweaks/QuickLoader.m").read_text()
        rt = (CY / "tweaks/RepoTweaks.m").read_text()
        for src, marker in ((ql, "[QuickLoader]"), (rt, "[RepoTweaks]")):
            self.assertIn("__block BOOL unsupportedPageZeroAttempted = NO;", src)
            self.assertIn("unsupportedPageZeroAttempted = YES;", src)
            self.assertIn("if (context.exception || unsupportedPageZeroAttempted)", src)
        self.assertIn("Script FAILED: system page zero is unavailable on iOS 27.", ql)
        self.assertIn("Script FAILED: system page zero is unavailable on iOS 27.", rt)


if __name__ == "__main__":
    unittest.main()
