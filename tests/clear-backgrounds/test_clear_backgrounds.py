#!/usr/bin/env python3
"""Clear Backgrounds: the methods really get replaced here, in stand-ins for SpringBoard's classes."""
import pathlib, plistlib, re, subprocess, tempfile
ROOT = pathlib.Path(__file__).resolve().parents[2]; CY = ROOT / "Cyanide"
S, M, H, P, A = ((CY / f).read_text() for f in ("SettingsViewController.m", "tweaks/clear_backgrounds.m", "tweaks/clear_backgrounds.h", "installer/PackageCatalog.m", "ios27_availability.m"))

key = "kSettingsClearBackgroundsEnabled"
for line in (f"{key}: @NO,", "kSettingsClearBackgroundsFolders: @YES,", "kSettingsClearBackgroundsOpenFolders: @YES,", "if (runClearBackgrounds) total++;", "|| runClearBackgrounds ||",
             "bool ok = settings_apply_clearbg(d);", "on ? settings_apply_clearbg(d) : settings_stop_clearbg_registered(NO)", "case SectionClearBackgrounds: return self.clearBackgroundsRows;",
             f'{{ {key}, "Clear Backgrounds", NULL, settings_stop_clearbg_registered, NULL, NULL, NO, NO }}'): assert S.count(line) == 1, line
for option in ("Folders", "OpenFolders"): assert re.search(rf"kSettingsClearBackgrounds{option}:\s+{key},", S)
assert P.count("enabledKey:" + key) == 1 and "            clearBackgrounds,\n" in P and "clearBackgrounds.settingsSection = kSecClearBackgrounds;" in P
# SpringBoard Tools is gone with it.
assert "map[kSettingsSBToolsWithTweaks] = kRetired;" in A and "lara(LaraToolSpringBoard): kRetired," in A and "@(LaraToolSpringBoard)" not in S
zh = plistlib.loads((CY / "Localization-zh-Hans.plist").read_bytes())["strings"]
for t in ("Clear Backgrounds", "Folders", "Open folders", "Clearing folder backgrounds"): assert t in zh, t

CODE = r"""
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#include <assert.h>
#define R_TIMEOUT 5
typedef uint64_t u;
@interface V : NSObject @property (strong) NSMutableArray *subviews; @property (weak) V *superview; @property BOOL glass, drawn; @end
@implementation V - (id)init { self = [super init]; _subviews = [NSMutableArray new]; return self; } - (id)add:(V *)v { [_subviews addObject:v]; v.superview = self; return v; } @end
@interface SBIconImageView : V @property (nonatomic) BOOL allowsGlassGrouping; @end
@implementation SBIconImageView
- (BOOL)shouldHaveGlass { return YES; }
- (void)applyOrRemoveGlassIfNecessary { BOOL g = [self shouldHaveGlass]; if (!g) self.drawn = NO; self.glass = g; }
- (void)setAllowsGlassGrouping:(BOOL)x { if (x == _allowsGlassGrouping) return; _allowsGlassGrouping = x; [self applyOrRemoveGlassIfNecessary]; self.drawn = self.glass; } @end
@interface SBFolderIconImageView : SBIconImageView @end
@implementation SBFolderIconImageView
#ifndef INHERITED
- (BOOL)shouldHaveGlass { return YES; }
#endif
@end
@interface SBFolderBackgroundView : V @end
@implementation SBFolderBackgroundView - (id)init { self = [super init]; [self updateGlass]; return self; } - (BOOL)usesGlass { return YES; } - (void)updateGlass { self.glass = [self usesGlass]; } @end
@interface SBIconView : V @property (strong) V *_iconImageView; @end
@implementation SBIconView @end
@interface SBIconListView : V @end
@implementation SBIconListView @end
@interface SBFloatyFolderView : V @end
@implementation SBFloatyFolderView @end
static SBIconListView *page, *inside; static SBIconImageView *app, *folder; static SBFolderBackgroundView *panel;
static id icon(V *list, Class kind) { SBIconView *v = [SBIconView new]; SBIconImageView *i = [kind new]; v._iconImageView = i; [list add:v]; i.allowsGlassGrouping = YES; return i; }
static int fail = -1, calls; static bool late, lastOK = true;
static bool gone(void) { lastOK = calls++ != fail; return !lastOK && !late; }
void log_user(const char *f, ...) {}
bool r_is_objc_ptr(u p) { return p > 0x10000; }
u r_class(const char *n) { return (u)objc_getClass(n); }
u r_sel(const char *n) { return (u)sel_registerName(n); }
bool r_last_call_ok(void) { return lastOK; }
bool r_last_main_ok(void) { return lastOK; }
void r_release(u o) { CFRelease((void *)o); }
u r_dlsym_call(int t, const char *n, u a, u b, u c, u d, u e, u f, u g, u h) {
    if (gone()) return 0;
    const bool lost = !lastOK; u r = ((u (*)(u, u, u, u, u, u, u, u))dlsym(RTLD_DEFAULT, n))(a, b, c, d, e, f, g, h); return lost ? 0 : r; }
u r_msg2(u o, const char *s, u a, u b, u c, u d) {
    if (gone()) return 0;
    const bool lost = !lastOK; u r = ((u (*)(u, SEL, u, u, u, u))objc_msgSend)(o, sel_registerName(s), a, b, c, d); return lost ? 0 : r; }
bool r_responds(u o, const char *s) { return r_msg2(o, "respondsToSelector:", r_sel(s), 0, 0, 0) & 0xff; }
u r_msg2_main_retained(u o, const char *s) { u r = r_msg2(o, s, 0, 0, 0, 0); if (r) CFRetain((void *)r); return r; }
u cyl_send(u o, const char *s, u a, u b) { return o ? r_msg2(o, s, a, b, 0, 0) : 0; }
u cyl_main(u o, const char *s, u a, u b) { return cyl_send(o, s, a, b); }
int sb_collect_views_in_windows_main(u k, u *out, int cap) { int n = 0; if (page) out[n++] = (u)page; if (inside) out[n++] = (u)inside; return n; }
int sb_collect_views_main(u root, u k, u *out, int cap) { int n = 0; for (V *v in ((__bridge V *)(void *)root).subviews) if ([v isKindOfClass:(__bridge Class)(void *)k]) out[n++] = (u)v; return n; }
""" + re.sub(r"#import .*\n", "", H) + re.sub(r"#import .*\n", "", M) + r"""
#define CLOSED (folder.glass && folder.drawn)
int main(int argc, char **argv) { @autoreleasepool {
    page = [SBIconListView new]; app = icon(page, SBIconImageView.class); folder = icon(page, SBFolderIconImageView.class);
    Method m = class_getInstanceMethod(SBFolderIconImageView.class, @selector(shouldHaveGlass)), o = class_getInstanceMethod(SBFolderBackgroundView.class, @selector(usesGlass));
    IMP real = method_getImplementation(m), realOpen = method_getImplementation(o);
    SBFloatyFolderView *opened = [SBFloatyFolderView new]; panel = [opened add:[SBFolderBackgroundView new]]; inside = [[opened add:[V new]] add:[SBIconListView new]];
    assert(CLOSED && app.glass && panel.glass);
#ifdef INHERITED
    assert(!clearbg_apply_in_session(true, true) && app.glass && [app shouldHaveGlass] && !panel.glass);      // every icon's: not touched
    assert(clearbg_stop_in_session() && panel.glass); return 0;
#endif
    if (argc > 1) {     // any one call fails, or its answer is lost: switching off still brings everything back
        fail = atoi(argv[1]); late = argc > 2; clearbg_apply_in_session(true, true); bool reached = calls > fail; fail = -1;
        assert(app.glass && clearbg_stop_in_session() && CLOSED && panel.glass && method_getImplementation(m) == real && method_getImplementation(o) == realOpen);
        calls = 0; clearbg_apply_in_session(true, true); calls = 0; fail = atoi(argv[1]); bool stopped = clearbg_stop_in_session(); fail = -1;
        assert(clearbg_stop_in_session() && CLOSED && panel.glass && method_getImplementation(m) == real && method_getImplementation(o) == realOpen);
        return reached ? 0 : 9; }
    assert(clearbg_stop_in_session() && method_getImplementation(m) == real && CLOSED);
    assert(clearbg_apply_in_session(true, false) && !folder.glass && panel.glass && app.glass);
    assert(clearbg_apply_in_session(false, true) && CLOSED && !panel.glass);
    assert(clearbg_apply_in_session(true, true) && clearbg_apply_in_session(true, true) && !folder.glass && !panel.glass && app.glass);
    assert(![(V *)icon(page, SBFolderIconImageView.class) glass] && ![[SBFolderBackgroundView new] glass] && [(V *)icon(page, SBIconImageView.class) glass]);     // later ones
    assert(clearbg_stop_in_session() && CLOSED && panel.glass && method_getImplementation(m) == real && method_getImplementation(o) == realOpen);
    } return 0; }
"""
with tempfile.TemporaryDirectory() as tmp:
    for n, extra in (("t", []), ("inherited", ["-DINHERITED"])):
        pathlib.Path(tmp, n + ".m").write_text(CODE)
        subprocess.run(["clang", "-w", "-O1", "-fobjc-arc", *extra, "-framework", "Foundation", f"{tmp}/{n}.m", "-o", f"{tmp}/{n}"], check=True)
    run = lambda *a: subprocess.run([f"{tmp}/{a[0]}", *map(str, a[1:])], timeout=60, stdout=subprocess.DEVNULL).returncode
    assert run("t") == 0 and run("inherited") == 0
    for late in ((), ("late",)):
        n = 0
        while (code := run("t", n, *late)) == 0: n += 1
        assert code == 9 and n > 30, (late, code, n)
print("clear backgrounds ok")
