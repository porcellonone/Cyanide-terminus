#!/usr/bin/env python3
"""CarPlay without Siri: the lift and the marker that keeps CarPlay running, for real in this process with this Mac's libxpc."""
import pathlib, plistlib, re, subprocess, tempfile
ROOT = pathlib.Path(__file__).resolve().parents[2]; CY = ROOT / "Cyanide"
S, M, P = ((CY / f).read_text() for f in ("SettingsViewController.m", "tweaks/carplay_siri.m", "installer/PackageCatalog.m"))
H = (CY / "tweaks/carplay_siri.h").read_text()

# Nothing still says it ends with the connection, and the new texts are translated.
zh = plistlib.loads((CY / "Localization-zh-Hans.plist").read_bytes())["strings"]
text = lambda s: s.replace('\\"', '"').replace("\\n", "\n")
footer = S[S.index('if (s == SectionCarPlay) {\n        return CyanideLocalized('):]; footer = text("".join(re.findall(r'@"((?:\\.|[^"])*)"', footer[:footer.index("}")])))
package = text(re.search(r'@"(Since iOS 18, CarPlay(?:\\.|[^"])*)"', P)[1])
result = text(re.search(r'finish\(ok, ok \? @"((?:\\.|[^"])*)"', S[S.index("void settings_carplay_unlock_async("):])[1])
for t in (footer, package, result): assert t in zh, t[:60]
assert "kept running" in footer and "kept running" in package and "until the car disconnects" not in S + M + P

CODE = r"""
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#include <assert.h>
#define R_TIMEOUT 5
typedef uint64_t u;
static bool assistant; static int created, updates; static bool refuse; static u last;
@interface AFPreferences : NSObject @end
@implementation AFPreferences
- (BOOL)assistantIsEnabled { return assistant; }
@end
@interface DBSiriMonitor : NSObject @end
@implementation DBSiriMonitor
- (BOOL)siriEnabled { return NO; }
- (void)changed:(id)n { if ([AFPreferences.new assistantIsEnabled]) updates++; }
@end
void log_user(const char *f, ...) {}
bool remote_call_run_main_loop(unsigned ms) { return true; }
bool r_is_objc_ptr(u p) { return p > 0x10000; }
u r_class(const char *n) { return (u)objc_getClass(n); }
u r_sel(const char *n) { return (u)sel_registerName(n); }
bool r_last_call_ok(void) { return true; }
void r_release(u o) { CFRelease((void *)o); }
u r_nsstr_retained(const char *s) { return (u)CFBridgingRetain(@(s)); }
u r_alloc_str(const char *s) { return (u)strdup(s); }
void r_free(u p) { memset((void *)p, '?', strlen((char *)p)); free((void *)p); }
u r_dlsym_call(int t, const char *n, u a, u b, u c, u d, u e, u f, u g, u h) {
    bool make = !strcmp(n, "os_transaction_create"); if (make && refuse) return 0;
    void *p = dlsym(RTLD_DEFAULT, n); assert(p);
    u r = ((u (*)(u, u, u, u, u, u, u, u))p)(a, b, c, d, e, f, g, h); if (make) { created++; last = r; } return r; }
u r_msg2(u o, const char *s, u a, u b, u c, u d) { return ((u (*)(u, SEL, u, u, u, u))dlsym(RTLD_DEFAULT, "objc_msgSend"))(o, sel_registerName(s), a, b, c, d); }
""" + re.sub(r"#import .*\n", "", H) + re.sub(r"#import .*\n", "", M[:M.index("bool carplaysiri_connected(void)")]) + r"""
int main(void) { @autoreleasepool {
    DBSiriMonitor *monitor = [DBSiriMonitor new];
    [NSNotificationCenter.defaultCenter addObserver:monitor selector:@selector(changed:) name:@"AFPreferencesDidChangeNotification" object:nil];
    assert(![monitor siriEnabled]);
    refuse = true; assert(cps_apply_in_session() == CarPlaySiriApplied && !cps_keep_running() && !created); refuse = false;   // the lift doesn't depend on it
    assert([monitor siriEnabled] && updates == 1 && ![AFPreferences.new assistantIsEnabled]);
    for (int i = 0; i < 3; i++) { @autoreleasepool { assert(cps_apply_in_session() == CarPlaySiriApplied); } }
    assert(created == 1 && updates == 4);                                                          // one is enough
    id kept = objc_getAssociatedObject(DBSiriMonitor.class, sel_registerName("siriEnabled"));
    assert(kept && (u)(__bridge void *)kept == last && strstr([[kept description] UTF8String], "transaction"));
    assert([DBSiriMonitor.new siriEnabled] && ![AFPreferences.new assistantIsEnabled]);          // the next connection's monitor, too
    puts("carplay keep running ok"); } }
"""
with tempfile.TemporaryDirectory() as tmp:
    pathlib.Path(tmp, "t.m").write_text(CODE)
    subprocess.run(["clang", "-w", "-fobjc-arc", "-framework", "Foundation", f"{tmp}/t.m", "-o", f"{tmp}/t"], check=True)
    raise SystemExit(subprocess.run([f"{tmp}/t"], timeout=60).returncode)
