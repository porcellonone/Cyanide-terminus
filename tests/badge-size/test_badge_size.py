#!/usr/bin/env python3
"""Home Layout Extras: badges follow the icon size or have their own, and come
back exactly.

Compiles the real ds_layout26_scale_badges and runs it against stand-in
SpringBoard layout objects."""
import pathlib, re, subprocess, sys, tempfile

SRC = (pathlib.Path(__file__).resolve().parents[2] / "Cyanide/tweaks/home_layout.m").read_text()
start = SRC.index("typedef struct { double width, height, fontSize, x, y; } RC_Badge;")
code = SRC[start:SRC.index("// Returns false with *unavailable = true", start)]
program = r"""
#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <objc/runtime.h>
#define R_TIMEOUT 1
@interface Badge : NSObject <NSCopying> @property CGSize size; @property double fontSize; @property CGPoint offset; @end
@implementation Badge
- (id)copyWithZone:(NSZone *)z { Badge *b = [Badge new]; b.size = self.size; b.fontSize = self.fontSize; b.offset = self.offset; return b; }
@end
@interface Config : NSObject @property (copy) Badge *iconAccessoryVisualConfiguration; @end
@implementation Config @end
@interface Layout : NSObject { @public id _accessoryFont, _accessoryBoldFont; } @end
@implementation Layout - (id)layoutForIconLocation:(id)l { return self; } @end
static uint64_t send(uint64_t o, const char *s, uint64_t a, uint64_t b) { return ((uint64_t(*)(uint64_t, SEL, uint64_t, uint64_t))objc_msgSend)(o, sel_registerName(s), a, b); }
static uint64_t r_msg2_main(uint64_t o, const char *s, uint64_t a, uint64_t b, uint64_t c, uint64_t d) { return send(o, s, a, b); }
static bool r_responds(uint64_t o, const char *s) { return [(id)o respondsToSelector:sel_registerName(s)]; }
static bool r_is_objc_ptr(uint64_t p) { return p > 0x10000; }
static bool r_last_main_ok(void) { return true; }
static void r_release(uint64_t o) { [(id)o release]; }
static uint64_t r_cfstr(const char *s) { return (uint64_t)@(s); }
static uint64_t r_alloc_str(const char *s) { return (uint64_t)strdup(s); }
static void r_free(uint64_t p) { free((void *)p); }
static uint64_t r_dlsym_call(int t, const char *n, uint64_t a, uint64_t b, uint64_t c, uint64_t d, uint64_t e, uint64_t f, uint64_t g, uint64_t h) {
    return !strcmp(n, "object_getClass") ? (uint64_t)object_getClass((id)a) : (uint64_t)class_getInstanceVariable((Class)a, (char *)b); }
static NSInvocation *inv(uint64_t o, const char *s, const void *a) {
    NSInvocation *i = [NSInvocation invocationWithMethodSignature:[(id)o methodSignatureForSelector:sel_registerName(s)]];
    i.selector = sel_registerName(s); if (a) [i setArgument:(void *)a atIndex:2]; [i invokeWithTarget:(id)o]; return i; }
static bool r_msg2_main_struct_ret(uint64_t o, const char *s, void *out, size_t n, const void *a, size_t z, const void *b, size_t y, const void *c, size_t x, const void *d, size_t w) {
    NSInvocation *i = inv(o, s, NULL); if (i.methodSignature.methodReturnLength != n) abort(); [i getReturnValue:out]; return true; }
static uint64_t r_msg2_main_raw(uint64_t o, const char *s, const void *a, size_t z, const void *b, size_t y, const void *c, size_t x, const void *d, size_t w) { inv(o, s, a); return 0; }
@interface Defaults : NSObject { NSMutableDictionary *d; } + (Defaults *)standardUserDefaults; @end
@implementation Defaults
+ (Defaults *)standardUserDefaults { static Defaults *s; return s ?: (s = [self new]); }
- (id)init { d = [NSMutableDictionary new]; return self; }
- (NSArray *)arrayForKey:(NSString *)k { return d[k]; }
- (void)setObject:(id)o forKey:(NSString *)k { d[k] = o; }
@end
#define NSUserDefaults Defaults
#define printf(...) ((void)0)
""" + code + r"""
#undef printf
static int bad;
static void expect(Config *c, double side, double font, double x, const char *what) {
    Badge *b = c.iconAccessoryVisualConfiguration;
    if (b.size.width != side || b.size.height != side || fabs(b.fontSize - font) > 1e-9 || fabs(b.offset.x - x) > 1e-9) {
        printf("FAIL %s: %.2f %.2f %.2f\n", what, b.size.width, b.fontSize, b.offset.x); bad++; } }
int main(void) { @autoreleasepool {
    for (int zero = 0; zero < 2; zero++) {
        Layout *l = [Layout new]; l->_accessoryFont = @"old"; l->_accessoryBoldFont = @"old";
        Config *c = [Config new]; Badge *shared = [Badge new];
        shared.size = zero ? CGSizeMake(0, 0) : CGSizeMake(26, 26); shared.fontSize = zero ? 0 : 16; shared.offset = CGPointMake(2, 2);
        c.iconAccessoryVisualConfiguration = shared;
        NSString *where = zero ? @"Zero" : @"Home";
        #define RUN(s) if (!ds_layout26_scale_badges((uint64_t)l, "x", (uint64_t)c, where, s)) { printf("FAIL run\n"); bad++; }
        RUN(1.0) expect(c, zero ? 0 : 26, zero ? 0 : 16, 2, "untouched at 100%");
        if (!l->_accessoryFont) bad++;
        RUN(0.75) expect(c, 20, 12, 1.5, "75%");
        if (l->_accessoryFont || l->_accessoryBoldFont) { printf("FAIL old fonts kept\n"); bad++; }
        RUN(0.75) expect(c, 20, 12, 1.5, "75% twice");
        RUN(1.2) expect(c, 31, 19.2, 2.4, "120% after 75%");
        RUN(1.0) expect(c, zero ? 0 : 26, zero ? 0 : 16, 2, "back to 100%");
        RUN(0.5) c.iconAccessoryVisualConfiguration = shared;   // a respring
        RUN(0.5) expect(c, 13, 8, 1, "50% after a respring");
    }
    printf("%s\n", bad ? "FAIL" : "ok"); return bad != 0; } }
"""
SETTINGS = (pathlib.Path(__file__).resolve().parents[2] / "Cyanide/SettingsViewController.m").read_text()
assert "kSettingsLayoutBadgesFollow: @YES," in SETTINGS
for key in ("BadgesFollow", "HomeBadgePct", "DockBadgePct"):   # a change puts the tweak back in the queue
    assert re.search(rf"kSettingsLayout{key}:\s+kSettingsLayoutExtrasEnabled,", SETTINGS), key
assert "if (![d boolForKey:kSettingsLayoutBadgesFollow]) {\n        NSInteger hb" in SETTINGS
assert "0.0, 0.0, 1.0, 1.0, 0.0, 0.0);" in SRC   # turned off: badges follow icons of 100 %
assert "ds_layout26_scale_badges(provider, t[i].location, t[i].cfg, t[i].where, scale)" in SRC
with tempfile.TemporaryDirectory() as d:
    f = pathlib.Path(d) / "t.m"
    f.write_text(program)
    subprocess.run(["clang", "-w", "-fno-objc-arc", "-framework", "Foundation", "-o", f"{d}/t", str(f)], check=True)
    sys.exit(subprocess.run([f"{d}/t"]).returncode)
