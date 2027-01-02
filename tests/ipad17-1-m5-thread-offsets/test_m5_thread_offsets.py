#!/usr/bin/env python3
"""iPad17,1 (M5) 24A437/24A446 rows use the live A20 thread layout.

The 24B156 row already had the corrected values; the 24A437 and 24A446 rows
kept a +0x8-shifted template even though t_tro is 0x420. The live jinsb run
reported in issue #304 confirmed these offsets and flag mismatches in the
profile's own ios-offsets-db cross-check.
"""
import pathlib
import subprocess
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[2]
KRW = ROOT / "Cyanide/terminus/sources/krw"

CASES = {
    ("24A437", "KRWDuoRemoteCallTarget24A437iPad17_1"): {
        "thread_task_threads": 0x410, "thread_t_tro": 0x420,
        "thread_control_port": 0x458, "thread_mutex_lck_mtx_data": 0x448,
        "thread_ctid": 0x4f8, "thread_mach_exc_os_reason": 0x3c0,
        "thread_mach_exc_type": 0x3c4, "thread_mach_exc_code": 0x3c8,
        "thread_mach_exc_subcode": 0x3d0, "thread_size": 0x5e0,
        "thread_zone_element_size": 0x7e0,
    },
    ("24A446", "KRWDuoRemoteCallTarget24A446iPad17_1"): {
        "thread_task_threads": 0x410, "thread_t_tro": 0x420,
        "thread_control_port": 0x458, "thread_mutex_lck_mtx_data": 0x448,
        "thread_ctid": 0x4f8, "thread_mach_exc_os_reason": 0x3c0,
        "thread_mach_exc_type": 0x3c4, "thread_mach_exc_code": 0x3c8,
        "thread_mach_exc_subcode": 0x3d0, "thread_size": 0x5e0,
        "thread_zone_element_size": 0x7e0,
    },
}

HARNESS = r'''
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/sysctl.h>

static const char *gBuild;
static int fake_sysctlbyname(const char *name, void *out, size_t *size,
                             void *newp, size_t newlen) {
    (void)newp; (void)newlen;
    const char *value = NULL;
    if (strcmp(name, "hw.machine") == 0) value = "iPad17,1";
    else if (strcmp(name, "kern.osversion") == 0) value = gBuild;
    if (!value || !out) return -1;
    size_t need = strlen(value) + 1;
    if (*size < need) return -1;
    memcpy(out, value, need);
    *size = need;
    return 0;
}

#define sysctlbyname fake_sysctlbyname
uint64_t TerminusResolvedAllproc = 0;
uint64_t TerminusResolvedPidHashDescriptor = 0;
uint64_t TerminusResolvedPlatformTaskPolicy = 0;
uint32_t TerminusResolvedProcTaskOffset = 0;
uint32_t TerminusResolvedThreadTROOffset = 0;
uint32_t TerminusResolvedThreadROTaskOffset = 0;
uint32_t TerminusResolvedTaskSharedSlideOffset = 0;
#include "offsets_24a94425.h"

int main(int argc, char **argv) {
    if (argc != 2) return 2;
    gBuild = argv[1];
    KRWDuoRemoteCallTarget target = KRWDuoRemoteCallCurrentTarget();
    if (target != KRWDuoRemoteCallTarget24A437iPad17_1 &&
        target != KRWDuoRemoteCallTarget24A446iPad17_1) return 3;
    const KRWDuoRemoteCallOffsets *o = KRWDuoRemoteCallOffsetsForCurrentTarget();
    if (!o) return 1;
    printf("thread_task_threads=0x%x\n", o->thread_task_threads);
    printf("thread_t_tro=0x%x\n", o->thread_t_tro);
    printf("thread_control_port=0x%x\n", o->thread_control_port);
    printf("thread_mutex_lck_mtx_data=0x%x\n", o->thread_mutex_lck_mtx_data);
    printf("thread_ctid=0x%x\n", o->thread_ctid);
    printf("thread_mach_exc_os_reason=0x%x\n", o->thread_mach_exc_os_reason);
    printf("thread_mach_exc_type=0x%x\n", o->thread_mach_exc_type);
    printf("thread_mach_exc_code=0x%x\n", o->thread_mach_exc_code);
    printf("thread_mach_exc_subcode=0x%x\n", o->thread_mach_exc_subcode);
    printf("thread_size=0x%x\n", o->thread_size);
    printf("thread_zone_element_size=0x%x\n", o->thread_zone_element_size);
    return 0;
}
'''

def main():
    with tempfile.TemporaryDirectory() as tmp:
        tmp = pathlib.Path(tmp)
        src = tmp / "t.c"
        src.write_text(HARNESS)
        exe = tmp / "t"
        subprocess.run(["clang", "-w", "-I", str(KRW), str(src), "-o", str(exe)], check=True)
        for (build, _enum), expected in CASES.items():
            out = subprocess.run([str(exe), build], check=True, capture_output=True, text=True).stdout
            got = dict(line.split("=", 1) for line in out.splitlines() if "=" in line)
            for name, want in expected.items():
                assert int(got[name], 16) == want, (build, name, got[name])
            # The A20 layout must not overlap the thread's t_tro field.
            assert int(got["thread_task_threads"], 16) < int(got["thread_t_tro"], 16)
    print("iPad17,1 M5 thread offsets ok")


if __name__ == "__main__":
    main()
