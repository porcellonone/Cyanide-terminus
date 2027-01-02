#!/usr/bin/env python3
"""Duo takes over the lock of one of Cyanide's threads only when no app switch is going on:
iOS touches all threads then, and the device would hang until the watchdog restarts it."""
import pathlib, subprocess, sys, tempfile
CY = pathlib.Path(__file__).resolve().parents[2] / "Cyanide"
exc, duo = (CY / "TaskRop/Exception.m").read_text(), (CY / "terminus/sources/krw/duo_milestone.m").read_text()
settings = (CY / "SettingsViewController.m").read_text()
wait = exc.split("// BEGIN app transition wait", 1)[1].split("// END app transition wait")[0]

# Every app state change is noted, before anything else.
for source, name in ((exc, "excport_gate_set_backgrounded(bool backgrounded)"), (exc, "excport_gate_set_terminating(void)"),
                     (settings, "settings_application_will_resign_active(void)")):
    assert source.split("void " + name + "\n{\n", 1)[1].lstrip().startswith("excport_note_app_transition();"), name

# The last thing before the lock is taken over is the wait; the reads are closed by then.
dance = duo[duo.index("static BOOL RCSetExceptionPortWithTRODance(\n    uint64_t selfTask"):]
hide = dance.index("if (!RCDuoHideDummyFromAccounting(")
take = dance.index("*dummyMutexSafe = NO;\n    RCLog")
first = dance.index("excport_wait_app_transition_settled();")
second = dance.index("excport_wait_app_transition_settled();", first + 1)
assert dance.index('RCReadSessionEnd(error, @"TRO wake resolution")') < first < hide < second < take < dance.index("RCDuoWorkerIOTROBegin(")

HARNESS = r'''
#include <assert.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <time.h>
#include <unistd.h>
#include <dispatch/dispatch.h>
static _Atomic int g_excport_terminating, g_excport_backgrounded, role = 1;
static int EXCPORT_ROLE(void) { return role; }
#define EXCPORT_APP_ROLE EXCPORT_ROLE
WAIT
static void *again(void *x) { usleep(1000000); excport_note_app_transition(); return 0; }
static void *demote(void *x) { usleep(4000000); role = 6; return 0; }
static void left(void) { excport_note_app_transition(); excport_note_app_left(); g_excport_backgrounded = 1; }
static void *flap(void *x) { for (int i = 0; i < 130; i++) { excport_note_app_transition(); usleep(100000); } return 0; }
static void near(unsigned ms, unsigned want) { printf("%u of %u ms\n", ms, want); assert(ms + 30 >= want && ms < want + 400); }
int main(int argc, char **argv) {
    pthread_t t;
    switch (argv[1][0]) {
    case '0': near(excport_wait_app_transition_settled(), 0); break;                              // no change yet
    case '1': excport_note_app_transition(); near(excport_wait_app_transition_settled(), 2000);
              near(excport_wait_app_transition_settled(), 0); break;                              // settled: at once
    case '2': excport_note_app_transition(); usleep(1500000); near(excport_wait_app_transition_settled(), 500); break;
    case '3': excport_note_app_transition(); pthread_create(&t, 0, again, 0); near(excport_wait_app_transition_settled(), 3000); break;
    case '4': g_excport_terminating = 1; excport_note_app_transition(); near(excport_wait_app_transition_settled(), 1000); break;
    case '5': pthread_create(&t, 0, flap, 0); usleep(50000); near(excport_wait_app_transition_settled(), 10000); break;   // never forever
    // In the background it waits until iOS has lowered the role (4 s on an iPad), then 2 s more.
    case '6': left(); pthread_create(&t, 0, demote, 0); near(excport_wait_app_transition_settled(), 6000);
              near(excport_wait_app_transition_settled(), 0); break;
    case '7': left(); near(excport_wait_app_transition_settled(), 10000);                          // only covered: once
              near(excport_wait_app_transition_settled(), 0); break;
    case '8': left(); g_excport_terminating = 1; near(excport_wait_app_transition_settled(), 1000); break;
    case '9': left(); usleep(10100000); role = 6; near(excport_wait_app_transition_settled(), 2000);  // changed unseen
              role = 1; near(excport_wait_app_transition_settled(), 10000); break;                 // coming back
    }
    return 0;
}
'''
with tempfile.TemporaryDirectory() as tmp:
    c = pathlib.Path(tmp) / "t.c"; c.write_text(HARNESS.replace("WAIT", wait))
    subprocess.run(["clang", "-UNDEBUG", "-w", str(c), "-o", tmp + "/t"], check=True)
    runs = [subprocess.Popen([tmp + "/t", str(i)]) for i in range(10)]
    assert [r.wait() for r in runs] == [0] * 10
gate = exc.split("void excport_gate_set_backgrounded(bool backgrounded)\n{", 1)[1]
assert gate.index("excport_note_app_left();") < gate.index("atomic_exchange(&g_excport_backgrounded")
print("app switch wait OK")
