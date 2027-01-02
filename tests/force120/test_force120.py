#!/usr/bin/env python3
"""Force 120 Hz: the launch method really gets replaced here, in a stand-in for FrontBoard's class."""
import pathlib, plistlib, re, subprocess, tempfile
ROOT = pathlib.Path(__file__).resolve().parents[2]; CY = ROOT / "Cyanide"
S, M, H, P, A = ((CY / f).read_text() for f in ("SettingsViewController.m", "tweaks/force120.m", "tweaks/force120.h", "installer/PackageCatalog.m", "ios27_availability.m"))

# In the queue, off at first; apps on and the Home Screen off; gone on 60 Hz screens.
key = "kSettingsForce120Enabled"
for line in (f"{key}: @NO,", "kSettingsForce120Apps: @YES,", "kSettingsForce120Home: @NO,", "if (runForce120) total++;", "|| runForce120 ||", "bool ok = settings_apply_force120(d);",
             "on ? settings_apply_force120(d) : settings_stop_force120_registered(NO)", "case SectionForce120: return self.force120Rows;",
             f'{{ {key}, "Force 120 Hz", NULL, settings_stop_force120_registered, NULL, NULL, NO, NO }}'): assert S.count(line) == 1, line
for option in ("Apps", "Home"): assert re.search(rf"kSettingsForce120{option}:\s+{key},", S)
assert P.count("enabledKey:" + key) == 1 and "            force120,\n" in P and "force120.settingsSection = kSecForce120;" in P
assert f"if (!force120_supported()) map[{key}] = kSlow;" in A and "isEqualToString:kSlow]" in A
zh = plistlib.loads((CY / "Localization-zh-Hans.plist").read_bytes())["strings"]
for t in ("Force 120 Hz", "Setting up 120 Hz", "Only for devices with a 120 Hz screen."): assert t in zh, t

CODE = r"""
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#include <assert.h>
#define R_TIMEOUT 5
typedef uint64_t u;
@interface UIScreen : NSObject @property (class, readonly) UIScreen *mainScreen; @property (readonly) NSInteger maximumFramesPerSecond; @end
@implementation UIScreen + (UIScreen *)mainScreen { return [self new]; } - (NSInteger)maximumFramesPerSecond { return 120; } @end
static NSDictionary *system_;
@interface FBApplicationProcess : NSObject + (id)_internalDebugEnvironmentVariables; @end
@implementation FBApplicationProcess + (id)_internalDebugEnvironmentVariables { return system_; } @end
static const char *name_(unsigned i) { return i == 126 ? "CA_FORCE_120HZ" : i < 293 ? "CA_OTHER" : NULL; }
static int fail = -1, calls; static bool lastOK = true, setting, stuck;
static bool late;   // the call happens, only its answer is lost
static bool gone(void) { lastOK = calls++ != fail; return !lastOK && !late; }
void log_user(const char *f, ...) {}
bool r_is_objc_ptr(u p) { return p > 0x10000; }
u r_class(const char *n) { return (u)objc_getClass(n); }
u r_sel(const char *n) { return (u)sel_registerName(n); }
bool r_last_call_ok(void) { return lastOK; }
void r_release(u o) { CFRelease((void *)o); }
u r_nsstr_retained(const char *s) { return (u)CFBridgingRetain(@(s)); }
u r_symbol(const char *n, const char *bundle, bool data) { u r = (u)dlsym(RTLD_DEFAULT, n); return gone() || !lastOK ? 0 : r; }
u r_dlsym_call(int t, const char *n, u a, u b, u c, u d, u e, u f, u g, u h) {
    if (gone()) return 0;
    const bool lost = !lastOK;
    if (!strcmp(n, "CAGetDebugOption")) { assert(a == 126); return lost ? 0 : setting; }
    if (!strcmp(n, "CASetDebugOption")) { assert(a == 126); if (!stuck) setting = b; return 0; }
    u r = ((u (*)(u, u, u, u, u, u, u, u))dlsym(RTLD_DEFAULT, n))(a, b, c, d, e, f, g, h); return lost ? 0 : r; }
u r_msg2(u o, const char *s, u a, u b, u c, u d) {
    if (gone()) return 0;
    const bool lost = !lastOK; u r = ((u (*)(u, SEL, u, u, u, u))objc_msgSend)(o, sel_registerName(s), a, b, c, d); return lost ? 0 : r; }
""" + re.sub(r"#import .*\n", "", H) + re.sub(r"#import .*\n", "", M).replace('dlsym(quartz, "CAGetDebugOptionEnvVariableName")', "name_") + r"""
#undef printf
static id launch(void) { return [FBApplicationProcess _internalDebugEnvironmentVariables]; }
#define STOCK (system_ ? [launch() isEqual:system_] : ![launch() count])
#define FAST [launch()[@"CA_FORCE_120HZ"] isEqual:@"1"]
int main(int argc, char **argv) { @autoreleasepool {
    Method m = class_getClassMethod(FBApplicationProcess.class, @selector(_internalDebugEnvironmentVariables)); IMP real = method_getImplementation(m);
    if (argc > 1) system_ = @{ @"A": @"b" };
    if (argc > 2) {     // any one call gets no answer: the launcher still works, and switching off brings the old answer back
        fail = atoi(argv[2]); late = argc > 3; bool ok = force120_apply_in_session(true, true); bool reached = calls > fail; fail = -1;
        assert(FAST || STOCK); assert([launch()[@"A"] isEqual:@"b"]); if (ok) assert(FAST && setting);
        assert(force120_stop_in_session() && STOCK && !setting);
        assert(force120_apply_in_session(true, true) && FAST && setting);
        return reached ? 0 : 9; }
    assert(force120_supported() && force120_stop_in_session() && method_getImplementation(m) == real);     // nothing to undo, nothing touched
    assert(force120_apply_in_session(false, true) && setting && method_getImplementation(m) == real);      // Home Screen only
    assert(force120_apply_in_session(true, false) && FAST && !setting && [launch() count] == [system_ count] + 1);
    assert(force120_apply_in_session(true, true) && FAST && setting);
    assert(force120_apply_in_session(false, true) && STOCK && setting);
    assert(force120_stop_in_session() && STOCK && !setting);
    stuck = true; assert(!force120_apply_in_session(true, true) && FAST); stuck = false;
    // Apps being opened all the while.
    __block _Atomic bool end = false; dispatch_group_t g = dispatch_group_create();
    for (int i = 0; i < 4; i++) dispatch_group_async(g, dispatch_get_global_queue(0, 0), ^{ while (!end) @autoreleasepool { id e = launch(); assert([e count] - [system_ count] <= 1); } });
    for (int i = 0; i < 3000; i++) @autoreleasepool { assert(i & 1 ? force120_stop_in_session() : force120_apply_in_session(true, false)); }
    end = true; dispatch_group_wait(g, DISPATCH_TIME_FOREVER);
    assert(STOCK); puts("force120 ok"); } return 0; }
"""
FOREIGN = CODE[:CODE.index("int main(")] + r"""int main(void) { @autoreleasepool {
    objc_setAssociatedObject(FBApplicationProcess.class, @selector(_internalDebugEnvironmentVariables), @{}, OBJC_ASSOCIATION_RETAIN);
    assert(!force120_apply_in_session(true, false) && !launch() && force120_stop_in_session()); } return 0; }"""      # another 120 Hz tweak: left alone
with tempfile.TemporaryDirectory() as tmp:
    for n, code in (("t", CODE), ("foreign", FOREIGN)):
        pathlib.Path(tmp, n + ".m").write_text(code)
        subprocess.run(["clang", "-w", "-O1", "-fobjc-arc", "-framework", "Foundation", f"{tmp}/{n}.m", "-o", f"{tmp}/{n}"], check=True)
    run = lambda *a: subprocess.run([f"{tmp}/{a[0]}", *map(str, a[1:])], timeout=60, stdout=subprocess.DEVNULL).returncode
    assert run("t") == 0 and run("t", "system") == 0 and run("foreign") == 0
    for late in ((), ("late",)):
        n = 0
        while (code := run("t", "system", n, *late)) == 0: n += 1
        assert code == 9 and n >= 15, (late, code, n)
print("force120 ok")
