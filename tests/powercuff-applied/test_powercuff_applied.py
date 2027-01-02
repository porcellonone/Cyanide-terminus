#!/usr/bin/env python3
"""Powercuff stays "applied" after kernel access ends, a respring or a
relaunch, until thermalmonitord exits or the device restarts. Runs the real
marker code from SettingsViewController.m."""
import pathlib, re, subprocess, tempfile

ROOT = pathlib.Path(__file__).resolve().parents[2]
SRC = (ROOT / "Cyanide/SettingsViewController.m").read_text()

def between(a, b):
    i = SRC.index(a)
    return SRC[i:SRC.index(b, i)]

markers = between("static NSSet<NSString *> *settings_springboard_oneshot_keys(void)\n{",
                  "// Applied tweaks the re-apply button put back")
status = between("static NSMutableSet<NSString *> *settings_reapply_requested_set(void)\n{",
                 "// SpringBoard Tools: anything set to")
clear = between("static BOOL settings_clear_all_applied_locked(void)\n{",
                "static NSArray<NSString *> *settings_rc_backed_tweak_keys(void)")
# Only its own screen starts it: runs, the queue and Packages leave it out.
run = between("static void settings_run_actions_internal(", "void settings_run_pending_actions_for_keys(")
assert "owercuff" not in run
backed = between("static NSArray<NSString *> *settings_rc_backed_tweak_keys(void)", "static void settings_reconcile_applied_from_defaults")
assert "Powercuff" not in backed      # reconciling would drop the marker of an active level
assert "com.cyanide.powercuff" not in (ROOT / "Cyanide/installer/PackageCatalog.m").read_text()
tool = between("static BOOL settings_apply_powercuff(NSString *level)", "static void settings_run_nano_apply_action")
assert tool.index("settings_try_claim_actions_lock(") < tool.index("powercuff_apply(")
assert "if (ok || level) settings_mark_tweak_applied(kSettingsPowercuffEnabled, ok && level);" in tool
screen = between("- (void)runPowercuffOn:(BOOL)on", "- (void)presentHotspotTTLControls")
assert screen.index("terminus_backend_needs_reopen()") < screen.index("settings_ensure_explicit_krw_async(")
# One left in the queue by an older version is taken out at launch.
assert "[defaults setBool:NO forKey:kSettingsPowercuffEnabled];" in SRC

keys = sorted(set(re.findall(r"\bk(?:Settings|SBMat)\w+", markers + status + clear)))
consts = "\n".join(f'static NSString *const {k} = @"{k}";' for k in keys)
HARNESS = r'''
#import <Foundation/Foundation.h>
#include <assert.h>
#include <errno.h>
#include <signal.h>
#include <sys/sysctl.h>
#include <sys/time.h>
#include <unistd.h>
@@CONSTS@@
static BOOL g_springboard_rc_ready; static int gRC, gThermal, gAlive;
static int remote_call_current_pid(void) { return gRC; }
static int powercuff_applied_pid(void) { return gThermal; }
static int fake_kill(pid_t p, int s) { if (p == gAlive) { errno = EPERM; } else errno = ESRCH; return -1; }
#define kill fake_kill
static BOOL settings_sbtools_has_changes(NSUserDefaults *d) { return NO; }
static NSMutableSet *settings_applied_keys_set(void) { static NSMutableSet *s; if (!s) s = [NSMutableSet set]; return s; }
@@CODE@@
int main(void) { @autoreleasepool {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    NSString *k = kSettingsPowercuffEnabled;
    settings_set_persisted_applied(k, NO);
    assert(settings_tweak_needs_apply(k));
    gThermal = gAlive = 321; settings_mark_tweak_applied(k, YES);
    assert(!settings_tweak_needs_apply(k));
    settings_clear_all_applied_locked();            // kernel access ended, or a relaunch
    assert(!settings_tweak_needs_apply(k));
    g_springboard_rc_ready = YES; gRC = 999;        // another SpringBoard, e.g. after a respring
    assert(!settings_tweak_needs_apply(k));
    settings_mark_tweak_needs_apply(k);             // level changed
    assert(settings_tweak_needs_apply(k));
    settings_mark_tweak_applied(k, YES); settings_clear_all_applied_locked();
    gAlive = 322;                                   // thermalmonitord restarted
    assert(settings_tweak_needs_apply(k));
    gThermal = gAlive = 322; settings_mark_tweak_applied(k, YES); settings_clear_all_applied_locked();
    [d setObject:@"another boot" forKey:settings_persisted_applied_boot_session_key(k)];
    [d setObject:@1 forKey:settings_persisted_applied_boot_key(k)];
    assert(settings_tweak_needs_apply(k));
    // Home Screen tweaks still follow their SpringBoard.
    k = kSettingsDSDoubleTapToLock; gRC = gAlive = 50; settings_mark_tweak_applied(k, YES);
    settings_clear_all_applied_locked(); assert(!settings_tweak_needs_apply(k));
    gRC = 51; assert(settings_tweak_needs_apply(k));
    // So does a theme: closing and reopening Cyanide does not ask for it again.
    k = kSettingsSnowBoardLiteEnabled; gRC = gAlive = 50; settings_mark_tweak_applied(k, YES);
    settings_clear_all_applied_locked(); g_springboard_rc_ready = NO; assert(!settings_tweak_needs_apply(k));
    gAlive = 51; assert(settings_tweak_needs_apply(k));      // respring
    [d removePersistentDomainForName:NSProcessInfo.processInfo.processName];
} return 0; }
'''
with tempfile.TemporaryDirectory() as t:
    t = pathlib.Path(t)
    (t / "t.m").write_text(HARNESS.replace("@@CONSTS@@", consts).replace("@@CODE@@", markers + status + clear))
    subprocess.run(["xcrun", "--sdk", "macosx", "clang", "-fobjc-arc", "-Wno-everything", str(t / "t.m"),
                    "-framework", "Foundation", "-o", str(t / "cyanide-powercuff-test")], check=True)
    subprocess.run([str(t / "cyanide-powercuff-test")], check=True, stdout=subprocess.DEVNULL)
print("PASS: Powercuff keeps its applied status until thermalmonitord exits or a restart")
