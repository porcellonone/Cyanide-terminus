#!/usr/bin/env python3
"""Hide Page Dots is in every tweak list, hides only the dots (never the control the Search button needs) and can undo it."""
import pathlib, re, subprocess, tempfile
CY = pathlib.Path(__file__).resolve().parents[2] / "Cyanide"
S, M, H, P = ((CY / f).read_text() for f in ("SettingsViewController.m", "tweaks/springboard_tweaks.m", "tweaks/springboard_tweaks.h", "installer/PackageCatalog.m"))
# Twice more: changing the slider option is about this tweak.
assert S.count("kSettingsDSHidePageDots") == S.count("kSettingsDSHideNewAppDots") + 2
assert ": [key isEqualToString:kSettingsDSPageDotsSlider] ? kSettingsDSHidePageDots : key;" in S
assert "kSettingsDSPageDotsSlider: @NO" in S and "pageDots.settingsSection = kSecPageDots;" in P
assert len(re.findall(r"\bhidePageDots\b", S)) == len(re.findall(r"\bhideNewAppDots\b", S))
assert P.count("enabledKey:kSettingsDSHidePageDots") == 1
ids = [x.strip() for x in re.search(r"typedef enum \{([^}]*)DSTweakCount", H).group(1).split(",")]
names = re.findall(r'@"(\w+)"', re.search(r"kDSTweakNames\[DSTweakCount\] = \{(.*?)\};", M, re.S).group(1))
assert ids.index("DSTweakPageDots") == names.index("pagedots")
line = re.search(r'printf\("(\[DST\] apply [^"]*)",(.*?)\);', S, re.S); assert line[1].count("%d") == line[2].count(",") + 1
def fn(sig):
    i = M.index("\n" + sig); return M[i:M.index("\n}\n", i) + 3]
undo = fn("bool springboard_tweak_undo_in_session(DSTweak tweak)")
assert "tweak == DSTweakPageDots && entries.count" in undo and "if (!ds_set_page_dots_hidden(false)) return false;" in undo
STUB = r"""
#import <Foundation/Foundation.h>
#include <stdbool.h>
enum { DSTweakPageDots };
enum { ROOT = 6, ACC, DOTS, CONTROL, LAYER, OURS, THEIRS, NAME, OTHER };
static int hidden, marks, mask, named; static bool old, odd;
// glass is what is on screen, shows what the accessory view believes.
static bool glass, shows, dead, styleDead, owned, acts, editing, noGlass, journal; static int undos, style;
// Both as in iOS 27.0.1: a change of the platter removes the glass.
static void setStyle(int to) { if (styleDead || style == to) return; style = to; glass = false; }
static void setShows(bool to) { if (dead || shows == to) return; shows = glass = to; }
static void touch(void) { if (style != 1) glass = false; }
// updatePageControlConfiguration, which SpringBoard also calls itself.
static void configure(void) { if (acts != editing) { acts = editing; setStyle(acts); } setShows(editing); }
static void ds_release_page_slider(void);
static bool ds_own_method(const char *c, const char *p, const char *s) {
    assert(!strcmp(c, "SBIconListPageControl") && !strcmp(p, "UIPageControl") && !strcmp(s, "setBackgroundStyle:")); return owned = true; }
static bool ds_set_page_dots_hidden(bool hidden);
bool springboard_tweak_undo_pending(int t) { return journal; }
bool springboard_tweak_undo_in_session(int t) {
    undos++; bool was = dead || styleDead; dead = styleDead = journal = false;
    if (!ds_set_page_dots_hidden(false)) return false;
    if (was) ds_release_page_slider();
    return true; }
static bool ds_force_method_zero(const char *c, const char *s) {
    assert(journal && glass);
    if (!strcmp(c, "SBIconListPageControl")) { assert(owned && !strcmp(s, "setBackgroundStyle:")); return styleDead = true; }
    assert(!strcmp(c, "SBFolderScrollAccessoryView") && !strcmp(s, "setShowsGlassBackground:")); return dead = true; }
uint64_t r_nsstr_retained(const char *s) { return NAME; }
void log_user(const char *f, ...) {}
void ds_read_class_name(uint64_t o, char *b, size_t n) { strlcpy(b, odd ? "UIView" : "_UIPageControlIndicatorContentView", n); }
void springboard_journal_begin(int t) { assert(t == DSTweakPageDots); }
void ds_journal_record(NSString *t, uint64_t a, uint64_t b, uint64_t c, int d, uint64_t e, uint64_t f) { journal = true; if (!mask) marks++; }
uint64_t r_class(const char *n) { return 1; }
bool r_is_objc_ptr(uint64_t p) { return p != 0; }
bool r_last_main_ok(void) { return true; }
bool r_responds_main(uint64_t o, const char *s) { return !old && !(noGlass && strstr(s, "lass")); }
uint64_t r_msg2_main(uint64_t o, const char *s, uint64_t a, uint64_t b, uint64_t c, uint64_t d) {
    if (!strcmp(s, "rootFolderView")) return ROOT;
    if (!strcmp(s, "scrollAccessoryView")) { assert(o == ROOT); return ACC; }
    assert(!strstr(s, "setActsAsButton"));                           // a tap would open Search
    if (!strcmp(s, "pageControl")) { assert(o == ACC); return CONTROL; }
    if (!strcmp(s, "actsAsButton")) { assert(o == CONTROL); return acts; }
    if (!strcmp(s, "backgroundStyle")) { assert(o == CONTROL); return style; }
    if (!strcmp(s, "setBackgroundStyle:")) { assert(o == CONTROL); setStyle((int)a); return 0; }
    if (!strcmp(s, "updatePageControlConfiguration")) { assert(o == ROOT); configure(); return 0; }
    if (!strcmp(s, "showsGlassBackground")) { assert(o == ACC); return shows; }
    if (!strcmp(s, "setShowsGlassBackground:")) { assert(o == ACC && a); setShows(true); return 0; }
    if (!strcmp(s, "_pageIndicatorsView")) { assert(o == ACC); return DOTS; }
    if (!strcmp(s, "setHidden:")) { assert(o == DOTS && !a); hidden = 0; return 0; }     // never hidden: that ends the swipe
    assert(!strstr(s, "lpha") && !strstr(s, "pacity") && !strstr(s, "Interaction"));
    if (!strcmp(s, "layer")) { assert(o == DOTS); return LAYER; }
    if (!strcmp(s, "mask")) return mask;
    if (!strcmp(s, "setMask:")) { assert(o == LAYER && (!a || named)); mask = (int)a; return 0; }
    if (!strcmp(s, "new")) return OURS;
    if (!strcmp(s, "setName:")) { assert(o == OURS); named = 1; return 0; }
    if (!strcmp(s, "name")) return o == OURS ? NAME : OTHER;
    if (!strcmp(s, "isEqualToString:")) return o == a;
    if (!strcmp(s, "release")) return 0;
    return 2; }
"""
MAIN = r"""
int main(void) {
    hidden = 1;                                                      // left by the first test build
    assert(springboard_tweak_hide_page_dots_in_session(false) && mask == OURS && !hidden && marks == 1);
    assert(springboard_tweak_hide_page_dots_in_session(false) && mask == OURS);     // again
    assert(ds_set_page_dots_hidden(false) && !mask);
    assert(ds_set_page_dots_hidden(false) && !mask);
    mask = THEIRS; assert(!springboard_tweak_hide_page_dots_in_session(false) && mask == THEIRS);
    assert(ds_set_page_dots_hidden(false) && mask == THEIRS); mask = 0;
    odd = true; assert(!springboard_tweak_hide_page_dots_in_session(false) && !mask); odd = false;
    old = true; assert(!springboard_tweak_hide_page_dots_in_session(false) && !mask);
    old = false; journal = false; undos = 0; assert(!glass && !dead);
    // The slider: on, and still there after a touch, editing and turning the screen.
    assert(springboard_tweak_hide_page_dots_in_session(true) && mask == OURS && glass && dead && styleDead && !acts);
    touch(); assert(glass);
    editing = true; configure(); assert(acts); touch(); editing = false; configure(); touch(); assert(glass && !acts);
    assert(springboard_tweak_hide_page_dots_in_session(true) && glass && !undos);     // again: no flash
    // What the first test build left: on by name, but a touch has removed it.
    styleDead = false; style = 0; glass = false;
    assert(springboard_tweak_hide_page_dots_in_session(true) && undos == 1); touch(); assert(glass);
    // A new Home Screen has no glass, while the setters do nothing.
    glass = shows = false; style = mask = 0; assert(springboard_tweak_hide_page_dots_in_session(true) && undos == 2); touch(); assert(glass);
    // Option off: the glass goes, the dots stay hidden, SpringBoard decides again.
    assert(springboard_tweak_hide_page_dots_in_session(false) && !glass && !shows && !style && !dead && mask == OURS && undos == 3);
    editing = true; configure(); touch(); assert(glass);
    // The first test build's leftovers with the option off: edit mode gets its glass again.
    editing = false; configure(); dead = shows = true; glass = false; journal = true;
    assert(springboard_tweak_hide_page_dots_in_session(false) && !dead && !shows);
    editing = true; configure(); assert(glass);
    // On, and off again, while editing.
    assert(springboard_tweak_hide_page_dots_in_session(true) && glass);
    assert(springboard_tweak_undo_in_session(DSTweakPageDots) && glass && shows && style == 1);
    assert(springboard_tweak_hide_page_dots_in_session(true)); editing = false; configure(); touch(); assert(glass);
    assert(springboard_tweak_undo_in_session(DSTweakPageDots) && !mask && !glass && !style && !dead);
    noGlass = true; assert(!springboard_tweak_hide_page_dots_in_session(true) && mask == OURS && !dead);
    puts("page dots ok"); }
"""
assert undo.index("ds_set_page_dots_hidden(false)") < undo.index("if (restored > 0) ds_release_page_slider();")
for path in CY.glob("Localization-*.plist"):
    text = path.read_text(encoding="utf-8")
    for key in ("Always show the empty slider", "Empty slider", re.search(r'SectionPageDots\) \{\n\s+return CyanideLocalized\(@"([^"]*)"', S)[1]):
        assert f"<key>{key}</key>" in text, (path.name, key)
code = fn("static uint64_t ds_root_folder_view(void)") + fn("static bool ds_set_view_masked(uint64_t view, bool masked)") + fn("static bool ds_set_page_dots_hidden(bool hidden)") + fn("static uint64_t ds_page_slider(void)") + fn("static bool ds_page_slider_shown(uint64_t slider)") + fn("static bool ds_show_page_slider(void)") + fn("static void ds_release_page_slider(void)") + fn("bool springboard_tweak_hide_page_dots_in_session(bool showSlider)")
with tempfile.TemporaryDirectory() as tmp:
    pathlib.Path(tmp, "t.m").write_text("#include <assert.h>\n" + STUB + code + MAIN)
    subprocess.run(["clang", "-w", "-fobjc-arc", "-framework", "Foundation", f"{tmp}/t.m", "-o", f"{tmp}/t"], check=True)
    raise SystemExit(subprocess.run([f"{tmp}/t"]).returncode)
