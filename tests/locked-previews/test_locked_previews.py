#!/usr/bin/env python3
"""Locked App Previews finds the locked apps on iOS 27 (isLocked) and iOS 18 (preview setting 3), and refreshes only those."""
import pathlib, subprocess, tempfile
M = (pathlib.Path(__file__).resolve().parents[2] / "Cyanide/tweaks/locked_previews.m").read_text()
M = "\n".join(l for l in M.split("\n") if not l.startswith('#import "'))
# The remote calls run in this process, on classes shaped like BulletinBoard's.
CODE = r"""
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <assert.h>
#include <dlfcn.h>
#define R_TIMEOUT 0
#define O(p) ((__bridge id)(void *)(p))
#define P(o) ((uint64_t)(__bridge void *)(o))
static NSMutableArray *keep; static char said[400]; static bool unreadable;
uint64_t lockedpreviews_find_bbserver(void); uint64_t lockedpreviews_saved_section_info(uint64_t server);
void log_user(const char *f, ...) { va_list a; va_start(a, f); vsnprintf(said, sizeof said, f, a); va_end(a); }
@interface BBAppProtectionMonitor : NSObject @end
@implementation BBAppProtectionMonitor
- (BOOL)isApplicationLocked:(NSString *)b { return [b hasPrefix:@"locked"]; } @end
@interface BBSectionInfo : NSObject
@property NSString *sectionID; @property NSInteger contentPreviewSetting;
#if IOS27
@property (getter=isLocked) BOOL locked;
#endif
@end
@implementation BBSectionInfo @end
@interface Store : NSObject @property NSDictionary *sectionInfoByID; @end
@implementation Store @end
@interface BBServer : NSObject { @public Store *_sectionInfoStore; } @property NSSet *asked; @end
@implementation BBServer
- (void)protectionStateChangedForBundleIdentifiers:(NSSet *)ids {
    self.asked = ids;
    for (NSString *i in ids) { BBSectionInfo *s = _sectionInfoStore.sectionInfoByID[i]; BOOL l = [[BBAppProtectionMonitor new] isApplicationLocked:i];
#if IOS27
        s.locked = l;
#else
        if (l) s.contentPreviewSetting = 3; else if (s.contentPreviewSetting == 3) s.contentPreviewSetting = 0;
#endif
    } } @end
static BBServer *server; uint64_t __server;
uint64_t r_class(const char *n) { return P(objc_getClass(n)); }
uint64_t r_sel(const char *n) { return (uint64_t)sel_registerName(n); }
bool r_is_objc_ptr(uint64_t p) { return p != 0; }
bool r_last_call_ok(void) { return true; }
bool r_responds(uint64_t o, const char *s) { return [O(o) respondsToSelector:sel_registerName(s)]; }
uint64_t r_ivar_value(uint64_t o, const char *n) { return unreadable ? 0 : P(object_getIvar(O(o), class_getInstanceVariable(object_getClass(O(o)), n))); }
uint64_t r_nsstr_retained(const char *s) { id o = @(s); [keep addObject:o]; return P(o); }
void r_release(uint64_t o) {}
uint64_t r_msg2(uint64_t o, const char *s, uint64_t a, uint64_t b, uint64_t c, uint64_t d) {
    SEL q = sel_registerName(s);
    char t[8]; method_getReturnType(class_getInstanceMethod(object_getClass(O(o)), q), t, sizeof t);
    if (*t != '@') return ((uint64_t (*)(id, SEL, uint64_t))objc_msgSend)(O(o), q, a);
    // predicateWithFormat: is variadic
    id r = !strcmp(s, "predicateWithFormat:") ? [NSPredicate predicateWithFormat:O(a)] : ((id (*)(id, SEL, uint64_t))objc_msgSend)(O(o), q, a);
    if (r) [keep addObject:r]; return P(r); }
uint64_t r_dlsym_call(int t, const char *n, uint64_t a, uint64_t b, uint64_t c, uint64_t d, uint64_t e, uint64_t f, uint64_t g, uint64_t h) {
    return ((uint64_t (*)(uint64_t, uint64_t, uint64_t))dlsym(RTLD_DEFAULT, n))(a, b, c); }
uint64_t r_symbol(const char *n, const char *l, bool x) { return (uint64_t)(&__server); }
bool remote_read(uint64_t a, void *p, uint64_t n) { return false; }
""" + M.replace("return lockedpreviews_find_bbserver();", "return P(server);") + r"""
static BBSectionInfo *add(NSString *i, BOOL locked, NSInteger setting) {
    BBSectionInfo *s = [BBSectionInfo new]; s.sectionID = i; s.contentPreviewSetting = setting;
#if IOS27
    s.locked = locked;
#else
    if (locked) s.contentPreviewSetting = 3;
#endif
    return s; }
static BOOL hidden(NSString *i) { BBSectionInfo *s = server->_sectionInfoStore.sectionInfoByID[i];
#if IOS27
    return s.locked;
#else
    return s.contentPreviewSetting == 3;
#endif
}
int main(void) { @autoreleasepool {
    keep = [NSMutableArray new]; server = [BBServer new]; server->_sectionInfoStore = [Store new];
    server->_sectionInfoStore.sectionInfoByID = @{ @"locked.mail": add(@"locked.mail", YES, 0), @"locked.x": add(@"locked.x", YES, 0), @"open.app": add(@"open.app", NO, 1) };
    assert(lockedpreviews_apply_in_session() && strstr(said, "restored for 2"));
    NSSet *both = [NSSet setWithObjects:@"locked.mail", @"locked.x", nil];
    assert([server.asked isEqual:both] && !hidden(@"locked.mail") && !hidden(@"locked.x"));
    assert(lockedpreviews_apply_in_session() && strstr(said, "Already active"));     // nothing left to do
    assert(lockedpreviews_relock_pending());
    assert(lockedpreviews_stop_in_session() && hidden(@"locked.mail") && hidden(@"locked.x") && !hidden(@"open.app"));
    assert(!lockedpreviews_relock_pending());
    server->_sectionInfoStore.sectionInfoByID = @{ @"open.app": add(@"open.app", NO, 1) };
    assert(lockedpreviews_apply_in_session() && strstr(said, "No app is set") && lockedpreviews_stop_in_session());
    unreadable = true; assert(!lockedpreviews_apply_in_session() && strstr(said, "could not be read") && lockedpreviews_relock_pending());
    unreadable = false; assert(lockedpreviews_stop_in_session());
    // From the log of an iPhone 17 Pro Max: BBServer, and words that failed to read.
    assert(lp_may_be_object(0x50000799cb48180) && lp_may_be_object(0x799cb48180) && lp_may_be_object(0x282d04180));
    uint64_t junk[] = { 0xe035000100000000, 0x2280202042d30, 0x100799dabba80, 0x69880202042d30, 0xff00799c47a000, 0x1f00799db12a00, 0xc010000000000000, 0x19900000000, 0x500 };
    for (int i = 0; i < sizeof junk / 8; i++) assert(!lp_may_be_object(junk[i]));
    printf("locked previews ok (iOS 27: %d)\n", IOS27); } }
"""
with tempfile.TemporaryDirectory() as tmp:
    pathlib.Path(tmp, "t.m").write_text(CODE)
    for ios27 in (0, 1):
        subprocess.run(["clang", "-w", "-fobjc-arc", f"-DIOS27={ios27}", "-framework", "Foundation", f"{tmp}/t.m", "-o", f"{tmp}/t"], check=True)
        subprocess.run([f"{tmp}/t"], check=True)
