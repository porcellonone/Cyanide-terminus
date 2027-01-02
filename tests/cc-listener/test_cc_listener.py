#!/usr/bin/env python3
"""CC Toggles: the listener runs for real here, on signals through this Mac's notifyd; only the switch and the restarts are stand-ins."""
import json, os, pathlib, plistlib, re, subprocess, tempfile
ROOT = pathlib.Path(__file__).resolve().parents[2]; CY = ROOT / "Cyanide"
S, M, H, P, R = ((CY / f).read_text() for f in ("SettingsViewController.m", "tweaks/cc_listener.m", "tweaks/cc_listener.h", "installer/PackageCatalog.m", "ControlReloader.swift"))
W = (ROOT / "CyanideControls/LocationServicesControl.swift").read_text(); B = (ROOT / "CyanideControls/PowerControls.swift").read_text()

# The button and SpringBoard agree on the names.
names = re.findall(r'#define CC_LISTENER_\w+\s+"([^"]+)"', H)
assert len(names) == 4 and all(f'"{n}"' in W for n in names)
# iOS would start the app for the quick buttons if the app knew their intents.
assert "struct QuickLocationIntent" in W and "            QuickLocationControl()\n" in W
for q in ("QuickRespring", "QuickReboot"): assert f"struct {q}Intent" in B and f"            {q}Control()\n" in W
assert not any(re.search("Quick(Location|Respring|Reboot)Intent", f.read_text()) for f in [*CY.rglob("*.swift"), ROOT / "CyanideControls/PowerActionIntents.swift", ROOT / "CyanideControls/SetLocationServicesIntent.swift"])
quick = W[W.index("struct QuickLocationIntent"):]; assert "openAppWhenRun" not in quick
project = (ROOT / "Cyanide.xcodeproj/project.pbxproj").read_text()
excluded = re.search(r'Exceptions for "CyanideControls" folder in "Cyanide" target \*/ = \{.*?membershipExceptions = \((.*?)\);', project, re.S)
assert excluded and "LocationServicesControl.swift" in excluded[1] and "PowerControls.swift" in excluded[1]
kind = re.findall(r'static let kind = "([^"]+)"', W) + re.findall(r'struct Quick\w+Control.*?static let kind = "([^"]+)"', B, re.S); assert len(kind) == 3 and all(f'"{k}"' in R for k in kind)
# The older ones, which opened the app, are gone. CarPlay's work isn't SpringBoard's, so it still does.
assert sorted(re.findall(r"^            (\w+)Control\(\)$", W, re.M)) == ["CarPlay", "QuickLocation", "QuickReboot", "QuickRespring"]
assert sorted(re.findall(r"^struct (\w+)Control: ControlWidget", W + B, re.M)) == ["CarPlay", "QuickLocation", "QuickReboot", "QuickRespring"]
# In the queue, off at first, nothing to configure, undone by a respring.
zh = plistlib.loads((CY / "Localization-zh-Hans.plist").read_bytes())["strings"]
key = "kSettingsCCTogglesEnabled"
assert f"{key}: @NO," in S and P.count("enabledKey:" + key) == 1 and "ccToggles.settingsSection" not in P and "            ccToggles,\n" in P
assert f"            {key},\n" in S and f'{{ {key}, "CC Toggles", NULL, settings_stop_cctoggles_registered, NULL, NULL, NO, NO }}' in S
for use in ("if (runCCToggles) total++;", "|| runCCToggles ||", "bool ok = settings_apply_cctoggles(d);", "on ? settings_apply_cctoggles(d) : settings_stop_cctoggles_registered(NO)", '"Setting up the Control Center buttons"'):
    assert S.count(use) == 1, use
assert "CC Toggles" in zh and "Setting up the Control Center buttons" in zh
texts = json.loads((ROOT / "CyanideControls/Localizable.xcstrings").read_text())["strings"]
for t in ("CC Location Toggle", "CC Respring", "CC Reboot", "Run Cyanide first", "Turns Location Services on or off without opening Cyanide. Needs the CC Toggles package.",
          "Restarts SpringBoard without opening Cyanide. Needs the CC Toggles package.", "Restarts the device without opening Cyanide. Needs the CC Toggles package."):
    assert f'"{t}"' in W + B and set(texts[t]["localizations"]) == set(texts["Location Services"]["localizations"]), t

CODE = r"""
#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <notify.h>
#import <dlfcn.h>
#import <pthread.h>
#include <assert.h>
#include <sys/resource.h>
#define R_TIMEOUT 5
typedef uint64_t u;
static int changes, state = -1; static bool refuse, failState;
@interface CLLocationManager : NSObject @end
@implementation CLLocationManager
+ (void)setLocationServicesEnabled:(BOOL)on { assert(NSThread.isMainThread); changes++; state = on; }
+ (BOOL)respondsToSelector:(SEL)s { return refuse ? NO : [super respondsToSelector:s]; }
@end
static int resprings, reboots;
@interface FBSystemService : NSObject @end
@implementation FBSystemService
+ (id)sharedInstance { static id one; if (!one) one = [self new]; return one; }
- (void)exitAndRelaunch:(BOOL)again { assert(NSThread.isMainThread && again); resprings++; }
- (void)shutdownAndReboot:(BOOL)again { assert(NSThread.isMainThread && again); reboots++; }
@end
void log_user(const char *f, ...) {}
bool r_is_objc_ptr(u p) { return p > 0x10000; }
u r_class(const char *n) { return (u)objc_getClass(n); }
u r_sel(const char *n) { return (u)sel_registerName(n); }
bool r_last_main_ok(void) { return true; }
bool r_last_call_ok(void) { return true; }
// Like the real one, objects that come back are kept alive.
static u send(u o, const char *s, u a, u b, u c, u d) {
    u r = ((u (*)(u, SEL, u, u, u, u))objc_msgSend)(o, sel_registerName(s), a, b, c, d);
    Method m = class_getInstanceMethod(object_getClass((__bridge id)(void *)o), sel_registerName(s)); char t[8] = {0};
    if (m) method_getReturnType(m, t, 8);
    if (t[0] == '@' && r > 0x10000) CFRetain((void *)r);
    return r; }
u r_msg2(u o, const char *s, u a, u b, u c, u d) { return send(o, s, a, b, c, d); }
u r_msg2_main(u o, const char *s, u a, u b, u c, u d) { return send(o, s, a, b, c, d); }
bool r_responds(u o, const char *s) { return send(o, "respondsToSelector:", r_sel(s), 0, 0, 0) & 0xff; }
void r_release(u o) { if (o) CFRelease((void *)o); }
u r_nsstr_retained(const char *s) { return (u)CFBridgingRetain([NSString stringWithUTF8String:s]); }
u r_dlsym_call(int t, const char *n, u a, u b, u c, u d, u e, u f, u g, u h) {
    if (failState && !strcmp(n, "notify_set_state")) return 1;
    void *p = dlsym(RTLD_DEFAULT, n); assert(p); return ((u (*)(u, u, u, u, u, u, u, u))p)(a, b, c, d, e, f, g, h); }
u r_alloc_str(const char *s) { return (u)strdup(s); }
void r_free(u p) { free((void *)p); }
bool remote_write64(u p, u v) { *(u *)p = v; return true; }
bool remote_write(u p, const void *b, size_t n) { memcpy((void *)p, b, n); return true; }
bool remote_read(u p, void *b, size_t n) { memcpy(b, (void *)p, n); return true; }
u cyl_send(u o, const char *s, u a, u b) { return r_is_objc_ptr(o) ? r_msg2(o, s, a, b, 0, 0) : 0; }
u cyl_main(u o, const char *s, u a, u b) { return cyl_send(o, s, a, b); }
u cyl_get(u o, const char *k) { return r_is_objc_ptr(o) ? (u)CFBridgingRetain([(__bridge id)(void *)o valueForKey:@(k)]) : 0; }
bool cyl_set(u o, const char *k, u v) { [(__bridge id)(void *)o setValue:(__bridge id)(void *)v forKey:@(k)]; return true; }
u cyl_number(double v) { return (u)CFBridgingRetain(@(v)); }
""" + re.sub(r"#import .*\n", "", H) + re.sub(r"#import .*\n", "", M) + r"""
#undef printf
static u ready(void) { int t; u s = 9; notify_register_check(CC_LISTENER_LOCATION_ON, &t); notify_get_state(t, &s); notify_cancel(t); return s; }
static void turn(double s) { CFRunLoopRunInMode(kCFRunLoopDefaultMode, s, false); }
static void post(const char *n, int want) { int before = changes; notify_post(n); for (int i = 0; i < 60 && changes == before; i++) turn(.05); assert(changes > before && state == want); }
static double cpu(void) { struct rusage r; getrusage(RUSAGE_SELF, &r); return r.ru_utime.tv_sec + r.ru_stime.tv_sec + (r.ru_utime.tv_usec + r.ru_stime.tv_usec) / 1e6; }
int main(void) { @autoreleasepool {
    refuse = true; assert(!cclistener_apply_in_session() && !ready()); refuse = false;
    failState = true; assert(!cclistener_apply_in_session() && !ready()); failState = false;   // half set up: taken back
    notify_post(CC_LISTENER_LOCATION_ON); turn(.3); assert(!changes);
    assert(cclistener_stop_in_session());                                                       // nothing there
    assert(cclistener_apply_in_session() && ready() == CC_LISTENER_READY && !changes);
    for (int i = 0; i < 5; i++) { post(CC_LISTENER_LOCATION_OFF, 0); post(CC_LISTENER_LOCATION_ON, 1); }
    assert(cclistener_apply_in_session() && ready()); changes = 0;                               // again: still one
    post(CC_LISTENER_LOCATION_OFF, 0); turn(.3); assert(changes == 1);
    double used = cpu(); turn(1); assert(cpu() - used < .1);                                           // asleep
    assert(cclistener_stop_in_session() && !ready()); changes = 0;
    notify_post(CC_LISTENER_LOCATION_ON); used = cpu(); turn(1); assert(!changes && cpu() - used < .1);   // no closed file read in a loop
    // Each signal does its own thing and nothing else.
    assert(cclistener_apply_in_session() && ready() && !resprings && !reboots); changes = 0;
    notify_post(CC_LISTENER_RESPRING); for (int i = 0; i < 60 && !resprings; i++) turn(.05);
    turn(.2); assert(resprings == 1 && !reboots && !changes);
    notify_post(CC_LISTENER_REBOOT); for (int i = 0; i < 60 && !reboots; i++) turn(.05);
    turn(.2); assert(resprings == 1 && reboots == 1 && !changes);
    post(CC_LISTENER_LOCATION_ON, 1); assert(resprings == 1 && reboots == 1);
    assert(cclistener_stop_in_session() && !ready()); changes = 0;
    notify_post(CC_LISTENER_RESPRING); notify_post(CC_LISTENER_REBOOT); notify_post(CC_LISTENER_LOCATION_OFF); turn(.4);
    assert(resprings == 1 && reboots == 1 && !changes);
    puts("cc listener ok"); } }
"""
CODE = CODE.replace("com.zeroxjf.ios-cyanide1.", f"test.cyanide.{os.getpid()}.")
with tempfile.TemporaryDirectory() as tmp:
    pathlib.Path(tmp, "t.m").write_text(CODE)
    subprocess.run(["clang", "-w", "-fobjc-arc", "-framework", "Foundation", f"{tmp}/t.m", "-o", f"{tmp}/t"], check=True)
    raise SystemExit(subprocess.run([f"{tmp}/t"], timeout=60).returncode)
