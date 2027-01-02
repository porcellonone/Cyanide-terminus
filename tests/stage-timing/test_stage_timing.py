#!/usr/bin/env python3
"""r_perf_reset() inside a stage must not make the stage's settle time wrap around."""
import pathlib
import re
import subprocess
import tempfile
import unittest

SRC = pathlib.Path(__file__).resolve().parents[2] / "Cyanide/tweaks/remote_objc.m"


def function(source, signature):
    start = source.index(signature)
    return source[start:source.index("\n}\n", start) + 3]


class StageTimingTests(unittest.TestCase):
    def test_reset_keeps_the_running_total(self):
        source = SRC.read_text()
        counters = "\n".join(re.findall(r"^static uint64_t g(?:RemoteMsgCount|Settle\w+) = 0;.*$", source, re.M))
        code = f"""
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <assert.h>
static pthread_mutex_t gSettleLock = PTHREAD_MUTEX_INITIALIZER;
{counters}
{function(source, "void r_perf_report(const char *label)")}
{function(source, "void r_perf_reset(void)")}
int main(void) {{
    gSettleSleptUS = 50000;                 // slept before the stage
    uint64_t before = gSettleSleptUS;
    r_perf_reset();
    r_perf_report("a");                     // nothing since the reset
    gSettleSleptUS += 20000;
    r_perf_report("b");
    assert(gSettleSleptUS - before == 20000);
    return 0;
}}
"""
        with tempfile.TemporaryDirectory() as tmp:
            src, exe = pathlib.Path(tmp, "t.c"), pathlib.Path(tmp, "t")
            src.write_text(code)
            subprocess.run(["xcrun", "clang", "-Wall", str(src), "-o", str(exe)], check=True)
            run = subprocess.run([str(exe)], capture_output=True, text=True)
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertIn("a: 0 remote messages, 0 settles, 0 ms slept", run.stdout)
        self.assertIn("b: 0 remote messages, 0 settles, 20 ms slept", run.stdout)


if __name__ == "__main__":
    unittest.main()
