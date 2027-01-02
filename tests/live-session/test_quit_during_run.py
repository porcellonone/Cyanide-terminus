#!/usr/bin/env python3
"""Closing Cyanide during a run stops the run before its next step, with the connection still
open: the quit cleanup waits for that and disconnects. No retry or queued run starts anymore."""
import pathlib, re, subprocess, tempfile
S = (pathlib.Path(__file__).resolve().parents[2] / "Cyanide/SettingsViewController.m").read_text()
def fn(sig):
    i = S.index("\n" + sig + "\n{"); return S[i:S.index("\n}\n", i) + 3]
MESSAGE = re.search(r"static NSString \* const kSettingsRunClosedMessage = .*;", S).group(0)
SRC = r'''
#import <Foundation/Foundation.h>
static volatile int g_settings_termination_cleanup_started, g_settings_actions_running; static int destroyed; static bool lost, wasRestarted;
enum { kSettingsLockFree, kSettingsLockAction, kSettingsLockRun };
#define log_user(...)
static bool remote_call_duo_session_lost(bool *restarted) { *restarted = wasRestarted; return lost; }
static void settings_destroy_springboard_remote_call_locked_internal_ex(const char *r, BOOL n, BOOL p) { destroyed++; }
''' + MESSAGE + fn("static NSString *settings_run_session_lost_locked(void)") + fn("static int settings_try_claim_run_slot(void)") + r'''
int main(void) { @autoreleasepool {
    assert(!settings_run_session_lost_locked() && settings_try_claim_run_slot() == kSettingsLockFree);
    g_settings_actions_running = 0; g_settings_termination_cleanup_started = 1;
    assert(settings_run_session_lost_locked() == kSettingsRunClosedMessage && !destroyed);   // the quit cleanup needs it
    assert(settings_try_claim_run_slot() != kSettingsLockFree && !g_settings_actions_running);
    g_settings_termination_cleanup_started = 0; lost = true;
    assert(settings_run_session_lost_locked() && destroyed == 1); puts("quit ok"); } }
'''
with tempfile.TemporaryDirectory() as t:
    t = pathlib.Path(t); (t / "m.m").write_text(SRC)
    subprocess.run(["xcrun", "clang", "-fobjc-arc", "-Wno-everything", "-include", "assert.h", "-framework", "Foundation", t / "m.m", "-o", t / "t"], check=True)
    r = subprocess.run([t / "t"], capture_output=True, text=True, timeout=60); assert r.returncode == 0, r.stderr
    print(r.stdout.strip())
run = S[S.index("\nstatic void settings_run_actions_internal("):S.index("\nvoid settings_run_actions(void)")]
# After kernel access, before connecting; and never a new connection while quitting.
armed = run.index('"[OK] Kernel r/w armed')
assert armed < run.index("if (g_settings_termination_cleanup_started)", armed) < run.index('"Opening SpringBoard injection channel"')
connect = S[S.index("if (g_settings_termination_cleanup_started) return NO;"):]
assert connect.index("&g_springboard_session_opening, 1") < connect.index("TerminusDuoGeneralSessionStart(&duoError)") < connect.index("if (started) g_springboard_rc_ready = 1;") < connect.index("__sync_lock_release(&g_springboard_session_opening)")
# The quit flag is set before the wait, and the run always gives the lock back.
quit_ = fn("void settings_best_effort_termination_cleanup(const char *reason)")
assert quit_.index("&g_settings_termination_cleanup_started, 1") < quit_.index("settings_acquire_actions_lock_wait(") < quit_.index("settings_terminal_kexploit_cleanup_sync_internal(why)")
assert "__sync_lock_release(&g_settings_actions_running);" in run[run.index("@finally"):]
print("quit paths ok")
