#!/usr/bin/env python3
"""A theme is applied once: each app icon gets the theme's image and no layers, icons the
theme lacks get their own back, and nothing about it keeps a SpringBoard session open."""
import pathlib, re, subprocess, tempfile
CY = pathlib.Path(__file__).resolve().parents[2] / "Cyanide"
T, S = (CY / "tweaks/themer.m").read_text(), (CY / "SettingsViewController.m").read_text()
def fn(t, sig):
    i = t.index("\n" + sig); return t[i:t.index("\n}\n", i) + 3]
def between(a, b): return T[T.index(a):T.index(b)]
SRC = r'''
#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#define R_TIMEOUT 0
#define U(o) ((uint64_t)(__bridge void *)(o))
#define O(p) ((__bridge id)(void *)(p))
typedef uint64_t (*F)(uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t);
static bool failSetClass; static int uploads;
uint64_t r_symbol(const char*n,const char*b,bool data){ assert(b&&!data); return (uint64_t)dlsym(RTLD_DEFAULT,n); }
uint64_t r_dlsym_call(int t,const char*n,uint64_t a,uint64_t b,uint64_t c,uint64_t d,uint64_t e,uint64_t f,uint64_t g,uint64_t h){
    if (failSetClass && !strcmp(n, "object_setClass")) return 0;
    return ((F)dlsym(RTLD_DEFAULT,n))(a,b,c,d,e,f,g,h); }
bool r_is_objc_ptr(uint64_t p){return p>4096;} bool r_last_call_ok(void){return true;} bool r_last_main_ok(void){return true;} uint32_t r_settle_us(uint32_t u){return 0;}
uint64_t r_sel(const char*n){return(uint64_t)(void*)sel_registerName(n);} uint64_t r_class(const char*n){return U(objc_getClass(n));}
uint64_t r_alloc_str(const char*s){return(uint64_t)strdup(s);} void r_free(uint64_t p){free((void*)p);}
bool remote_read(uint64_t s,void*d,uint64_t n){memcpy(d,(void*)s,n);return true;} bool remote_read_string(uint64_t s,char*d,size_t n){strlcpy(d,(char*)s,n);return true;}
uint64_t r_msg2(uint64_t o,const char*s,uint64_t a,uint64_t b,uint64_t c,uint64_t d){return o?((uint64_t(*)(uint64_t,SEL,uint64_t,uint64_t,uint64_t,uint64_t))objc_msgSend)(o,sel_registerName(s),a,b,c,d):0;}
uint64_t r_msg(uint64_t o,uint64_t s,uint64_t a,uint64_t b,uint64_t c,uint64_t d){return r_msg2(o,sel_getName((SEL)(void*)s),a,b,c,d);}
uint64_t cyl_send(uint64_t o,const char*s,uint64_t a,uint64_t b){return r_msg2(o,s,a,b,0,0);} uint64_t cyl_main(uint64_t o,const char*s,uint64_t a,uint64_t b){return r_msg2(o,s,a,b,0,0);}
uint64_t r_msg2_main_retained(uint64_t o,const char*s){uint64_t v=r_msg2(o,s,0,0,0,0);if(v)CFRetain((void*)v);return v;} void r_release(uint64_t o){if(o)CFRelease((void*)o);}
bool r_responds(uint64_t o,const char*s){return o&&(r_msg2(o,"respondsToSelector:",r_sel(s),0,0,0)&0xff);} uint64_t r_nsstr_retained(const char*s){return(uint64_t)CFBridgingRetain([[NSString alloc]initWithUTF8String:s]);}
int sb_collect_views_in_windows_main(uint64_t c,uint64_t*o,int n){return 0;} int sb_collect_views_main(uint64_t v,uint64_t c,uint64_t*o,int n){return 0;}
static NSData *themer_prepared_png(NSData *d) { return d; }
static uint64_t themer_build_remote_uiimage_from_data(NSData *d, const char *b) { uploads++; return (uint64_t)CFBridgingRetain([@"image of " stringByAppendingString:@(b)]); }

@interface App : NSObject @property NSString *bundleIdentifier; @end
@implementation App @end
@interface SBIconImageView : NSObject @end
@implementation SBIconImageView @end
@interface SBIcon : NSObject @property int reloads; @end
@implementation SBIcon
- (BOOL)supportsIconLayers { return YES; }
- (id)makeIconLayerWithInfo:(id)a traitCollection:(id)b context:(id)c options:(NSUInteger)d { return @"layer"; }
- (id)makeIconImageWithInfo:(id)a traitCollection:(id)b context:(id)c options:(NSUInteger)d { return @"stock"; }
- (id)iconImageWithInfo:(id)a traitCollection:(id)b context:(id)c options:(NSUInteger)d { return @"stock"; }
- (id)iconImageWithInfo:(id)a traitCollection:(id)b options:(NSUInteger)d { return @"stock"; }
- (Class)iconImageViewClassForLocation:(id)l { return NSString.class; }
- (void)reloadIconImage { self.reloads++; }
@end
@interface SBHApplicationIcon : SBIcon @property App *application; @end
@implementation SBHApplicationIcon @end
@interface SBApplicationIcon : SBHApplicationIcon @end
@implementation SBApplicationIcon @end
@interface SBHClockApplicationIcon : SBHApplicationIcon @end      // not an SBApplicationIcon
@implementation SBHClockApplicationIcon @end
@interface Model : NSObject @property NSSet *leafIcons; @end
@implementation Model @end
@interface Manager : NSObject @property Model *iconModel; @property int resets; @end
@implementation Manager - (void)resetAllIconImageCaches { self.resets++; } @end
@interface SBIconController : NSObject @property Manager *iconManager; @end
@implementation SBIconController + (id)sharedInstance { static id c; if (!c) c = [self new]; return c; } @end
''' + re.search(r"#define THEMED_ANY.*?#define THEMED_PREFIX[^\n]*\n", T, re.S).group() \
    + between("static const char *const kThemerImageMethods[]", "#pragma mark - Theme files") \
    + fn(T, "static NSData *themer_theme_data_for_bundle(") \
    + "".join(fn(T, s) for s in ("static void themer_read_class_object_name(", "static uint64_t themer_lookup_class(",
                                 "static bool themer_add_method(", "static uint64_t themer_remote_symbol_addr(")) \
    + between("#pragma mark - The icons", "#pragma mark - Apply and stop") + r'''
static id make(Class c, NSString *bundle) { SBHApplicationIcon *i = [c new]; i.application = [App new]; i.application.bundleIdentifier = bundle; return i; }
static void check(SBHApplicationIcon *i, bool themed) {
    id want = themed ? [@"image of " stringByAppendingString:i.application.bundleIdentifier] : @"stock";
    assert([[i makeIconImageWithInfo:@1 traitCollection:@2 context:@3 options:4] isEqual:want]);
    assert([[i iconImageWithInfo:@1 traitCollection:@2 context:@3 options:4] isEqual:want]);
    assert([[i iconImageWithInfo:@1 traitCollection:@2 options:4] isEqual:want]);
    assert(i.supportsIconLayers == !themed && ([i makeIconLayerWithInfo:@1 traitCollection:@2 context:@3 options:4] == nil) == themed);
    assert([i iconImageViewClassForLocation:@"x"] == (themed ? SBIconImageView.class : NSString.class)); }
int main(void) { @autoreleasepool {
    NSData *x = [NSData dataWithBytes:"x" length:1];
    NSDictionary *d = @{@"a.app": x, @"com.apple.mobiletimer": x, @"not.installed": x};
#define HAS(b) (themer_theme_data_for_bundle(d, b) != nil)
    assert(HAS(@"a.app") && HAS(@"a.app.XFB567J6A6") && !HAS(@"b.app.XFB567J6A6") && !HAS(nil) && !HAS(@""));
    assert(!HAS(@"a.app.CALCULATOR") && !HAS(@"a.app.xfb567j6a6") && !HAS(@"a.app.XFB567J6A") && !HAS(@".XFB567J6A6"));
    id a = make(SBApplicationIcon.class, @"a.app"), b = make(SBApplicationIcon.class, @"b.app"), empty = make(SBApplicationIcon.class, nil);
    id clock = make(SBHClockApplicationIcon.class, @"com.apple.mobiletimer"), copy = make(SBApplicationIcon.class, @"a.app.XFB567J6A6"), bookmark = [SBIcon new];
    assert(!themer_update_icons(d).reached);                      // no home screen
    Manager *m = [Manager new]; m.iconModel = [Model new]; m.iconModel.leafIcons = [NSSet setWithObjects:a, b, clock, copy, bookmark, empty, nil];
    [[SBIconController sharedInstance] setIconManager:m];
    ThemerResult r = themer_update_icons(d);
    assert(r.reached && r.themed == 3 && r.failed == 0 && r.restored == 0 && uploads == 3 && m.resets == 1);
    check(a, true); check(clock, true); check(copy, true); check(b, false); assert([a reloads] == 1 && [b reloads] == 0 && [bookmark reloads] == 0);
    r = themer_update_icons(@{@"b.app": x});                       // another theme
    assert(r.themed == 1 && r.restored == 3); check(a, false); check(clock, false); check(b, true);
    r = themer_update_icons(@{@"b.app": x}); assert(r.themed == 1 && !r.failed); check(b, true);   // again: no class on top of ours
    assert(class_getSuperclass(object_getClass(b)) == SBApplicationIcon.class);
    failSetClass = true; r = themer_update_icons(nil); assert(r.left == 1 && !r.restored); check(b, true); failSetClass = false;
    r = themer_update_icons(nil); assert(r.reached && r.restored == 1 && !r.left); check(b, false); assert(object_getClass(b) == SBApplicationIcon.class);
    puts("one-time theme ok"); } }
'''
with tempfile.TemporaryDirectory() as t:
    t = pathlib.Path(t); (t / "m.m").write_text(SRC)
    subprocess.run(["xcrun", "clang", "-fobjc-arc", "-Wno-everything", "-include", "assert.h", "-framework", "Foundation", t / "m.m", "-o", t / "t"], check=True)
    r = subprocess.run([t / "t"], capture_output=True, text=True); assert r.returncode == 0, r.stdout[-400:] + r.stderr
    print(r.stdout.strip().splitlines()[-1])
stop = fn(S, "static bool settings_stop_themer_registered(")
assert "return springboardWillDie || themer_restore_stock_in_session();" in stop
for key in ("Themer", "SnowBoardLite"):       # neither pins a session nor counts as live
    assert re.search(r"\{ kSettings%sEnabled, [^\n]*settings_stop_themer_registered, NULL, NULL, NO, NO \}" % key, S)
assert "themer_live" not in S and "themer_repair" not in S
live = (CY / "ios27_availability.m").read_text(); live = live[live.index("for (NSString *key in @["):live.index("map[key] = kLive")]
assert "SnowBoardLite" not in live and "Themer" not in live
clear = S[S.index("- (void)clearSnowBoardLiteTheme"):]; clear = clear[:clear.index("\n}\n")]
assert "settings_mark_tweak_applied" not in clear     # still applied: the next run restores the icons
print("snowboard lite ok")
