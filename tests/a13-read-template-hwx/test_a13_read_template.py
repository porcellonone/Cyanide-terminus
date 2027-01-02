#!/usr/bin/env python3
"""A13 redirect's native read planes come from the H13 read graph.

read_h12_template only carries the legacy 235/236 maps. A13 redirect kernels
report read-sink planes 237/238, so the plan must use read_h13_template; the
template loader retargets its ANE-subtype header to the live H12 subtype.
"""
import pathlib
import subprocess
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[2]
KRW = ROOT / "Cyanide/terminus/sources/krw"
RES = ROOT / "Cyanide/terminus/resources"

HARNESS = r'''
#import <Foundation/Foundation.h>
#include "hwx_layout.h"
#include <stdlib.h>
int main(int argc, char **argv) {
    if (argc != 4) return 2;
    NSData *data = [NSData dataWithContentsOfFile:@(argv[1])];
    uint32_t planes[4] = {(uint32_t)atoi(argv[2]), 251,
                          (uint32_t)atoi(argv[3]), 252};
    KRWHWXNativeReadLayout layout;
    NSString *error = nil;
    BOOL ok = KRWHWXResolveNativeReadLayout(data, planes, &layout, &error);
    printf("%d %s\n", ok, error.UTF8String ?: "");
    return ok ? 0 : 1;
}
'''


def resolve(exe, name, low, high):
    result = subprocess.run([str(exe), str(RES / name), str(low), str(high)],
                            capture_output=True, text=True)
    return result.returncode == 0, result.stdout.strip()


def main():
    h12 = (RES / "read_h12_template.hwx").read_bytes()
    h13 = (RES / "read_h13_template.hwx").read_bytes()
    assert len(h12) == len(h13) == 65536
    # The H13 graph is the H12 graph with the header subtype and the two
    # read-sink planes changed.
    changed = [i for i, (a, b) in enumerate(zip(h12, h13)) if a != b]
    assert changed == [8, 0x5320, 0x5540], [hex(i) for i in changed]
    assert h12[8] == 3 and h13[8] == 4
    assert h12[0x5320] == 235 and h13[0x5320] == 237
    assert h12[0x5540] == 236 and h13[0x5540] == 238
    with tempfile.TemporaryDirectory() as tmp:
        tmp = pathlib.Path(tmp)
        source = tmp / "t.m"
        source.write_text(HARNESS)
        exe = tmp / "t"
        subprocess.run([
            "clang", "-fobjc-arc", "-w", "-I", str(KRW), str(source),
            str(KRW / "hwx_layout.m"), "-framework", "Foundation", "-o", str(exe),
        ], check=True)
        assert resolve(exe, "read_h12_template.hwx", 235, 236)[0]
        assert resolve(exe, "read_h13_template.hwx", 237, 238)[0]
        assert not resolve(exe, "read_h12_template.hwx", 237, 238)[0]
        assert not resolve(exe, "read_h13_template.hwx", 235, 236)[0]
    print("A13 redirect read template resolves the H13 237/238 planes")


if __name__ == "__main__":
    main()
