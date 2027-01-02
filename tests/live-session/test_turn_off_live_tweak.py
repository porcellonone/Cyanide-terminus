#!/usr/bin/env python3
"""Turning off the last live tweak always removes it and closes the SpringBoard connection,
also when a tick is under way. Left open, SpringBoard hangs. Runs the shipped functions."""
import pathlib, re, subprocess, tempfile
S = (pathlib.Path(__file__).resolve().parents[2] / "Cyanide/SettingsViewController.m").read_text()
def fn(sig):
    i = S.index("\n" + sig + "\n{"); return S[i:S.index("\n}\n", i) + 3]
FUNCS = ["static BOOL settings_any_registered_live_loop_running(void)", "static BOOL settings_has_active_termination_live_tweak(void)",
         "static BOOL settings_has_persistent_springboard_remote_call_user(void)", "static BOOL settings_disabled_applied_springboard_cleanup_needed(NSUserDefaults *d)",
         "static void settings_note_live_tick(NSString *key, BOOL ok)", "static void settings_wait_disabled_live_loops_stopped(void)",
         "static BOOL settings_acquire_actions_lock_wait(const char *owner, uint64_t timeoutUS)",
         "static void settings_close_springboard_session_locked(const char *reason)",
         "NSArray<NSDictionary<NSString *, NSString *> *> *settings_running_live_tweaks(void)",
         "static void settings_turn_off_live_tweak(NSString *key)", "void settings_turn_off_running_live_tweak(NSString *key)"]
SRC = r'''
#import <Foundation/Foundation.h>
#include <unistd.h>
typedef struct { __unsafe_unretained NSString *key; const char *name; void (*requestStop)(void); bool (*stop)(BOOL); void (*forget)(void); BOOL (*isRunning)(void); BOOL keepsSpringBoardSession, cleanupOnTermination; } SettingsSpringBoardTweakCleanupEntry;
static useconds_t slowClose; static volatile int busy; enum { kSettingsLockFree };
static int settings_try_claim_action_slot(void) { return __sync_val_compare_and_swap(&busy, 0, 1); }
static uint64_t settings_now_us(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1000; }
static volatile int g_springboard_session_opening, g_springboard_session_closing; static const uint64_t kSettingsSessionCloseWaitUS = 7000000;
static volatile int g_springboard_rc_ready = 1, bar, other, stopAsked, closed, inTick; static NSMutableSet *applied; static NSMutableDictionary *on;
@interface Fake : NSUserDefaults @end
@implementation Fake - (BOOL)boolForKey:(NSString *)k { @synchronized (on) { return [on[k] boolValue]; } }
- (void)setBool:(BOOL)v forKey:(NSString *)k { @synchronized (on) { on[k] = @(v); } } @end
@interface NSUserDefaults (T) @end
@implementation NSUserDefaults (T) + (NSUserDefaults *)standardUserDefaults { static Fake *f; if (!f) f = [[Fake alloc] initWithSuiteName:@"x"]; return f; } @end
static void set(NSString *k, BOOL v) { @synchronized (on) { on[k] = @(v); } }
static void settings_mark_tweak_applied(NSString *k, BOOL a) { @synchronized (applied) { if (a) [applied addObject:k]; else [applied removeObject:k]; } }
static BOOL settings_tweak_is_applied(NSString *k) { @synchronized (applied) { return [applied containsObject:k]; } }
static id settings_rc_lock(void) { static id l; static dispatch_once_t o; dispatch_once(&o, ^{ l = [NSObject new]; }); return l; }
static void ask(void) { stopAsked = 1; } static BOOL barRuns(void) { return bar; } static BOOL otherRuns(void) { return other; } static int stops; static bool stopE(BOOL x) { stops++; return true; }
static NSString *kSettingsStatBarEnabled = @"StatBarEnabled"; static void settings_end_statbar_background_task_async(const char *w) {}
#define log_user(...)
#define names() [[settings_running_live_tweaks() valueForKey:@"name"] componentsJoinedByString:@","]
static void settings_each_springboard_cleanup_entry(void (^b)(const SettingsSpringBoardTweakCleanupEntry *)) {
    const SettingsSpringBoardTweakCleanupEntry e[] = {{@"bar","bar",ask,stopE,NULL,barRuns,YES,YES},{@"other","other",ask,stopE,NULL,otherRuns,YES,YES},{@"once","once",NULL,stopE,NULL,NULL,NO,NO},{@"motion","motion",ask,stopE,NULL,NULL,YES,YES},{nil,"none",NULL,NULL,NULL,NULL,NO,NO}};
    for (int i = 0; i < 5; i++) b(&e[i]); }
static NSString *settings_registered_live_loop_status_string(void) { return @""; } static void settings_notify_package_queue_changed_async(void) {}
static void settings_destroy_springboard_remote_call_locked_internal_ex(const char *r, BOOL n, BOOL p) { usleep(slowClose); g_springboard_rc_ready = 0; closed++; }
static void settings_close_springboard_session_locked(const char *reason);
static BOOL disconnecting, sawDisconnecting; static void settings_set_disconnecting(BOOL d) { disconnecting = d; sawDisconnecting |= d; }
static void settings_close_springboard_session_async(const char *r) { assert(disconnecting || !sawDisconnecting); @synchronized (settings_rc_lock()) { settings_close_springboard_session_locked(r); } settings_set_disconnecting(NO); }
''' + "".join(map(fn, FUNCS)) + r'''
static void loop(BOOL ok) {      // like the NSBar loop: a tick takes 300 ms, and the loop ends a little later
    bar = 1; stopAsked = 0; dispatch_async(dispatch_get_global_queue(0, 0), ^{ @autoreleasepool {
        while (!stopAsked && [NSUserDefaults.standardUserDefaults boolForKey:@"bar"]) {
            @synchronized (settings_rc_lock()) { if (![NSUserDefaults.standardUserDefaults boolForKey:@"bar"]) break; inTick = 1; usleep(300000); settings_note_live_tick(@"bar", ok); inTick = 0; }
            usleep(20000); }
        usleep(100000); bar = 0; } });
    while (!inTick) usleep(1000); }
static void reset(void) { applied = [NSMutableSet setWithObject:@"bar"]; on = [@{@"bar": @YES} mutableCopy]; g_springboard_rc_ready = 1; closed = 0; other = 0; }
static void spin(double s) { [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:s]]; }
int main(void) { @autoreleasepool {
    for (int ok = 0; ok < 2; ok++) {                       // Deactivate during a tick, good or failed
        reset(); loop(ok); set(@"bar", NO); while (inTick) usleep(1000);
        assert(settings_disabled_applied_springboard_cleanup_needed(NSUserDefaults.standardUserDefaults));   // the run finds it
        settings_wait_disabled_live_loops_stopped(); assert(!bar && !settings_has_persistent_springboard_remote_call_user());
        settings_close_springboard_session_locked("t"); assert(closed == 1); }
    reset(); loop(NO); while (inTick) usleep(1000); assert(!settings_tweak_is_applied(@"bar"));             // still on: a failed tick counts
    set(@"bar", NO); settings_wait_disabled_live_loops_stopped();
    reset(); loop(YES); set(@"bar", NO); settings_turn_off_live_tweak(@"bar"); spin(1.2);        // its switch
    assert(closed == 1 && !settings_tweak_is_applied(@"bar"));
    reset(); loop(YES); other = 1; set(@"other", YES); [applied addObject:@"other"]; set(@"bar", NO);        // another live tweak needs it
    settings_turn_off_live_tweak(@"bar"); spin(1.2); assert(!closed && g_springboard_rc_ready);
    reset(); loop(YES); set(@"bar", NO); settings_turn_off_live_tweak(@"bar"); set(@"bar", YES); spin(1.2); assert(!closed);   // back on
    set(@"bar", NO); spin(0.5);
    reset(); loop(YES); set(@"once", YES); [applied addObject:@"once"]; assert([names() isEqual:@"bar"]);   // the banner: only what needs Cyanide
    set(@"motion", YES); assert([names() isEqual:@"bar"]); [applied addObject:@"motion"]; assert([names() isEqual:@"bar,motion"]);
    [applied removeObject:@"motion"]; stops = 0; settings_turn_off_running_live_tweak(@"bar"); assert([names() isEqual:@""] && disconnecting);   // gone at once
    spin(1.2); assert(stops == 1 && closed == 1 && !bar && !settings_tweak_is_applied(@"bar") && settings_tweak_is_applied(@"once") && !disconnecting);
    reset(); sawDisconnecting = NO; loop(YES); other = 1; set(@"other", YES); settings_turn_off_running_live_tweak(@"bar"); spin(1.2); assert(!sawDisconnecting && !closed);   // another one still runs
    set(@"other", NO); other = 0;
    // Closing Cyanide while the connection closes waits for that, but not for a long run.
    reset(); on[@"bar"] = @NO; busy = 1; slowClose = 900000;
    dispatch_async(dispatch_get_global_queue(0, 0), ^{ @synchronized (settings_rc_lock()) { settings_close_springboard_session_locked("t"); } busy = 0; });
    while (!g_springboard_session_closing) usleep(1000);
    assert(settings_acquire_actions_lock_wait("quit", 200000) && closed == 1 && !g_springboard_session_closing);
    assert(busy && !settings_acquire_actions_lock_wait("quit", 200000));
    // Nor for one that hasn't connected yet. Connected, it waits until the run has stopped.
    g_springboard_rc_ready = 1; dispatch_async(dispatch_get_global_queue(0, 0), ^{ usleep(900000); busy = 0; });
    assert(settings_acquire_actions_lock_wait("quit", 200000));
    g_springboard_rc_ready = 0; g_springboard_session_opening = 1; dispatch_async(dispatch_get_global_queue(0, 0), ^{ usleep(900000); busy = 0; });
    assert(settings_acquire_actions_lock_wait("quit", 200000)); g_springboard_session_opening = 0;
    puts("turn off ok"); } }
'''
with tempfile.TemporaryDirectory() as t:
    t = pathlib.Path(t); (t / "m.m").write_text(SRC)
    subprocess.run(["xcrun", "clang", "-fobjc-arc", "-Wno-everything", "-include", "assert.h", "-framework", "Foundation", t / "m.m", "-o", t / "t"], check=True)
    r = subprocess.run([t / "t"], capture_output=True, text=True, timeout=60); assert r.returncode == 0, r.stderr
    print(r.stdout.strip())
none = S[S.index("            if (!hasRunWork) {"):]; none = none[:none.index("                return;")]
assert none.index("g_nsbar_live_stop_requested = 1") < none.index("settings_wait_disabled_live_loops_stopped();") < none.index("settings_close_springboard_session_locked(")
wait = "if (cleanupDisabledSpringBoardTweaks) settings_wait_disabled_live_loops_stopped();"
assert 0 < S.index("BOOL closedNonLiveRemoteCall = NO;") - S.index(wait) < 250
for k in ("NSBar", "NiceBarLite"):       # no tick clears the marker because the tweak was turned off
    for f in ("static void settings_start_%s_live_loop(void)", "static void settings_apply_%s_once_async(const char *reason)"):
        assert "settings_note_live_tick(kSettings%sEnabled, ok);" % k in fn(f % k.lower())
assert S.count("settings_turn_off_live_tweak(kSettings") == 6
print("turn off paths ok")
CY = pathlib.Path(__file__).resolve().parents[2] / "Cyanide/installer"
home, packages = (CY / "HomeViewController.m").read_text(), (CY / "PackagesViewController.m").read_text()
assert home.index("addArrangedSubview:self.liveTweaks]") < home.index("addArrangedSubview:[self buildHero]]")   # first on the main screen
assert "CYShowCard(weakSelf.tableView, card.hasTweaks ? card : nil)" in packages
print("banner ok")
