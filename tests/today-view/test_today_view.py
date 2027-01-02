#!/usr/bin/env python3
"""Disable Today View uses SpringBoard's own switch, can be undone, and Cylinder follows the pages it moves."""
import pathlib, re, subprocess, tempfile
CY = pathlib.Path(__file__).resolve().parents[2] / "Cyanide"
S, M, H, P = ((CY / f).read_text() for f in ("SettingsViewController.m", "tweaks/springboard_tweaks.m", "tweaks/springboard_tweaks.h", "installer/PackageCatalog.m"))
assert S.count("kSettingsDSDisableTodayView") == S.count("kSettingsDSHideNewAppDots")
assert len(re.findall(r"\bdisableTodayView\b", S)) == len(re.findall(r"\bhideNewAppDots\b", S))
assert P.count("enabledKey:kSettingsDSDisableTodayView") == 1
ids = [x.strip() for x in re.search(r"typedef enum \{([^}]*)DSTweakCount", H).group(1).split(",")]
names = re.findall(r'@"(\w+)"', re.search(r"kDSTweakNames\[DSTweakCount\] = \{(.*?)\};", M, re.S).group(1))
assert ids.index("DSTweakTodayView") == names.index("todayview")
line = re.search(r'printf\("(\[DST\] apply [^"]*)",(.*?)\);', S, re.S); assert line[1].count("%d") == line[2].count(",") + 1
# Cylinder: after a run, and after the switch in Settings was turned on or off.
MOVED = S.split("if (springboard_tweak_today_view_moved_pages()) {")[1:]
assert len(MOVED) == 2 and all("settings_refit_cylinder(d);" in m[:200] and "settings_refit_foldfx(d);" in m[:200] for m in MOVED)
assert "restoreLayoutExtras || pagesMoved) &&\n                               !settings_refit_cylinder(d)" in S
def fn(sig):
    i = M.index("\n" + sig); return M[i:M.index("\n}\n", i) + 3]
undo = fn("bool springboard_tweak_undo_in_session(DSTweak tweak)")
assert "tweak == DSTweakTodayView && entries.count" in undo and "if (!ds_set_today_view_hidden(false)) return false;\n        ds_update_dot_count();" in undo
CODE = r"""
#import <Foundation/Foundation.h>
#include <assert.h>
enum { DSTweakTodayView };
static int state, calls, marks; static bool old, none, stuck, lost;
enum { CLS = 1, IC, MGR, ROOT, PAGE, VIEW };
static int forced, counted;
uint64_t ds_root_folder_view(void) { return VIEW; }
bool ds_force_method_zero(const char *c, const char *s) {
    assert(state == 1 && !strcmp(c, "SBRootFolderView") && !strcmp(s, "_countOfLeadingCustomViewsThatShouldNotBeIndicatedInPageControl"));
    forced++; return true; }
void log_user(const char *f, ...) {}
void springboard_journal_begin(int t) {}
void ds_journal_record(NSString *t, uint64_t a, uint64_t b, uint64_t c, int d, uint64_t e, uint64_t f) { if (!calls) marks++; }
uint64_t r_class(const char *n) { return CLS; }
bool r_is_objc_ptr(uint64_t p) { return p != 0; }
bool r_last_main_ok(void) { return !lost; }
bool r_responds_main(uint64_t o, const char *s) { return !old; }
uint64_t r_msg2_main(uint64_t o, const char *s, uint64_t a, uint64_t b, uint64_t c, uint64_t d) {
    if (lost) return 0;
    if (!strcmp(s, "sharedInstance")) return IC;
    if (!strcmp(s, "iconManager")) return MGR;
    if (!strcmp(s, "rootFolderController")) return ROOT;
    if (!strcmp(s, "_updatePageControlNumberOfPages")) { assert(o == VIEW && forced > counted); counted++; return 0; }
    assert(o == ROOT);
    if (!strcmp(s, "leadingCustomViewController")) return none ? 0 : PAGE;
    if (!strcmp(s, "isLeadingCustomViewPageHidden")) return state;
    assert(!strcmp(s, "setLeadingCustomViewPageHidden:") && a != state);
    calls++; if (!stuck) state = (int)a; return 0; }
""" + "static bool g_ds_today_moved_pages = false;\n" + fn("bool springboard_tweak_today_view_moved_pages(void)") + fn("static bool ds_set_today_view_hidden(bool hidden)") + fn("static void ds_update_dot_count(void)") + fn("static void ds_fix_dots_without_today_view(void)") + fn("bool springboard_tweak_disable_today_view_in_session(void)") + r"""
#define on springboard_tweak_disable_today_view_in_session
#define moved springboard_tweak_today_view_moved_pages
int main(void) {
    assert(!moved());
    assert(on() && state == 1 && marks == 1 && moved() && !moved());
    assert(on() && calls == 1 && !moved());                 // again: nothing moves
    assert(ds_set_today_view_hidden(false) && !state && moved());
    stuck = true; assert(!on() && moved()); stuck = false;
    calls = 0; old = true; assert(!on() && !calls && !moved()); old = false;
    lost = true; assert(!on() && !calls); lost = false;
    none = true; assert(!on() && !calls && !moved());        // an overlay there, not a page
    assert(ds_set_today_view_hidden(false) && !calls);
    assert(forced == 2 && counted == 2);                     // the dots: only after the page is gone
    puts("today view ok"); }
"""
with tempfile.TemporaryDirectory() as tmp:
    pathlib.Path(tmp, "t.m").write_text(CODE)
    subprocess.run(["clang", "-w", "-fobjc-arc", "-framework", "Foundation", f"{tmp}/t.m", "-o", f"{tmp}/t"], check=True)
    raise SystemExit(subprocess.run([f"{tmp}/t"]).returncode)
