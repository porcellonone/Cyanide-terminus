#!/usr/bin/env python3
"""Spotlight Dismiss sets SpringBoard's own time limit below zero on every home screen, and the undo journal knows it."""
import pathlib, re, subprocess, tempfile
CY = pathlib.Path(__file__).resolve().parents[2] / "Cyanide"
S, M, H, P = ((CY / f).read_text() for f in ("SettingsViewController.m", "tweaks/springboard_tweaks.m", "tweaks/springboard_tweaks.h", "installer/PackageCatalog.m"))
assert S.count("kSettingsDSNoSpotlightReturn") == S.count("kSettingsDSHideNewAppDots")      # the same lists as a tweak that works
assert len(re.findall(r"\bnoSpotlightReturn\b", S)) == len(re.findall(r"\bhideNewAppDots\b", S))
assert "kSettingsDSNoSpotlightReturn:       @(DSTweakSpotlightReturn)" in S and "result.noSpotlightReturn = springboard_tweak_no_spotlight_return_in_session();" in S
assert P.count("enabledKey:kSettingsDSNoSpotlightReturn") == 1 and "spotlight.settingsSection" not in P  # nothing to configure
ids = [x.strip() for x in re.search(r"typedef enum \{([^}]*)DSTweakCount", H).group(1).split(",")]
names = re.findall(r'@"(\w+)"', re.search(r"kDSTweakNames\[DSTweakCount\] = \{(.*?)\};", M, re.S).group(1))
assert ids.index("DSTweakSpotlightReturn") == names.index("spotlight")
line = re.search(r'printf\("(\[DST\] apply [^"]*)",(.*?)\);', S, re.S); assert line[1].count("%d") == line[2].count(",") + 1
def fn(sig):
    i = M.index("\n" + sig); return M[i:M.index("\n}\n", i) + 3]
assert "springboard_journal_write(target," in fn("static bool ds_poke_double_ivar(")                # so turning it off puts 8 s back
CODE = r"""
#import <Foundation/Foundation.h>
#include <assert.h>
enum { DSTweakSpotlightReturn = 10 };
enum { CLS = 1, APP, SET, ALL, SCENE = 10, CTRL = 20, HOME = 30, POLICY = 40 };
static int scenes_n, homes_n, said, journal, held; static bool ipad, lost, shared, stuck; static double limit[2];
void log_user(const char *f, ...) { said++; }
void springboard_journal_begin(int t) { journal = t; }
uint64_t r_class(const char *n) { return CLS; }
bool r_is_objc_ptr(uint64_t p) { return p != 0; }
bool r_last_main_ok(void) { return !lost; }
void r_release(uint64_t o) { if (o) held--; }
bool r_responds_main(uint64_t o, const char *s) {
    if (!strcmp(s, "homeScreenController")) return o >= SCENE && o < SCENE + homes_n;       // not every scene has one
    assert(!strcmp(s, "connectedScenes") || !strcmp(s, "homeScreenViewController"));
    return !lost; }
uint64_t r_msg2_main(uint64_t o, const char *s, uint64_t a, uint64_t b, uint64_t c, uint64_t d) {
    if (lost) return 0;
    if (!strcmp(s, "sharedApplication")) return APP;
    if (!strcmp(s, "homeScreenController")) return o - SCENE + CTRL;
    if (!strcmp(s, "homeScreenViewController")) return o - CTRL + HOME;
    assert(!"no other selector"); return 0; }
// -returnToSpotlightPolicy is a direct method on iOS 27.0.1: it can't be sent.
uint64_t r_ivar_value(uint64_t o, const char *n) {
    assert(!strcmp(n, "_returnToSpotlightPolicy") && o >= HOME && o < POLICY);
    return ipad ? 0 : shared ? POLICY : o - HOME + POLICY; }
uint64_t r_msg2_main_retained(uint64_t o, const char *s) { if (lost) return 0; held++; return !strcmp(s, "connectedScenes") ? SET : ALL; }
int r_array_items_of_class(uint64_t a, uint64_t c, uint64_t *out, int cap) { for (int i = 0; i < scenes_n; i++) out[i] = SCENE + i; return scenes_n; }
uint64_t ds_object_class(uint64_t o) { return CLS; }
static int pokes;
bool ds_poke_double_ivar(uint64_t o, uint64_t c, const char *n, double v) {
    assert(journal == DSTweakSpotlightReturn && !strcmp(n, "_reactivationWindowDuration"));
    pokes++; if (!stuck) limit[o - POLICY] = v; return !stuck; }
""" + fn("bool springboard_tweak_no_spotlight_return_in_session(void)") + r"""
#define on springboard_tweak_no_spotlight_return_in_session
int main(void) {
    limit[0] = limit[1] = 8; scenes_n = 3; homes_n = 1;
    assert(on() && limit[0] < 0 && limit[1] == 8 && !said);
    homes_n = 2; assert(on() && limit[1] < 0);                     // iPhone Duo
    shared = true; pokes = 0; assert(on() && pokes == 1); shared = false;
    stuck = true; assert(!on() && !said); stuck = false;
    ipad = true; assert(!on() && said == 1); ipad = false;
    lost = true; assert(!on() && said == 1); lost = false;          // a lost connection isn't "not on this device"
    assert(!held); puts("spotlight return ok"); }
"""
with tempfile.TemporaryDirectory() as tmp:
    pathlib.Path(tmp, "t.m").write_text(CODE)
    subprocess.run(["clang", "-w", "-fobjc-arc", "-framework", "Foundation", f"{tmp}/t.m", "-o", f"{tmp}/t"], check=True)
    raise SystemExit(subprocess.run([f"{tmp}/t"]).returncode)
