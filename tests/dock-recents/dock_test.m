// Runs dock_recents.m against stand-ins for SpringBoard's Dock that follow the
// rules read from iOS 27.0.1, with its assertion. gBetween opens an app after
// every single remote step, the worst moment included.
#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <assert.h>
#include <dlfcn.h>

typedef struct { uint16_t columns, rows; } Grid;
static int gAsserts, gBetween, gApp; static BOOL gLock;

@interface Recents : NSObject { @public NSMutableOrderedSet *_recentDisplayItems; unsigned long long _maxDisplayItems; } @end
@implementation Recents
- (id)recentDisplayItems { return _recentDisplayItems; }
- (void)setRecentDisplayItems:(NSOrderedSet *)s { _recentDisplayItems = [NSMutableOrderedSet orderedSetWithOrderedSet:s]; }
@end
@interface FloatDefaults : NSObject @property BOOL recentsEnabled, appLibraryEnabled; @end
@implementation FloatDefaults @end
@interface Icons : NSObject @property Grid gridSize; @end
@implementation Icons @end
@interface Model : NSObject { @public BOOL _pad; unsigned long long _maxSuggestions; NSMutableOrderedSet *_currentRecentDisplayItemsSortedByRecency; }
@property (strong) Recents *recentsController; @property (strong) FloatDefaults *floatingDockDefaults; @end
@implementation Model
- (unsigned long long)maxSuggestions { return _maxSuggestions; }
- (void)_reloadRecentsAndSuggestions {
    NSMutableOrderedSet *s = [NSMutableOrderedSet orderedSet];
    if (self.floatingDockDefaults.recentsEnabled)
        for (id item in self.recentsController->_recentDisplayItems) { if (s.count >= _maxSuggestions) break; [s addObject:item]; }
    _currentRecentDisplayItemsSortedByRecency = s;
}
- (void)open:(id)item {
    if (!self.floatingDockDefaults.recentsEnabled) return;
    Recents *r = self.recentsController;
    [r->_recentDisplayItems removeObject:item]; [r->_recentDisplayItems insertObject:item atIndex:0];
    if (r->_recentDisplayItems.count > r->_maxDisplayItems) [r->_recentDisplayItems removeObjectAtIndex:r->_recentDisplayItems.count - 1];
    NSMutableOrderedSet *s = _currentRecentDisplayItemsSortedByRecency;
    [s removeObject:item]; [s insertObject:item atIndex:0];
    if ((long)s.count - (long)_maxSuggestions >= 2) gAsserts++;
    if (s.count > _maxSuggestions) [s removeObjectAtIndex:s.count - 1];
}
@end
@interface SugView : NSObject { @public unsigned long long _numberOfRecents; }
@property (strong) Model *suggestionsModel; @property (strong) Icons *suggestionsIconListModel; @end
@implementation SugView @end
@interface Thing : NSObject @property (strong) id floatingDockController, floatingDockViewController, suggestionsViewController; @end
@implementation Thing @end
@interface UIApplication : NSObject @property (strong) NSSet *connectedScenes; + (instancetype)sharedApplication; @end
@implementation UIApplication + (instancetype)sharedApplication { static id a; if (!a) a = [self new]; return a; } @end
@interface MedusaSettings : NSObject @property double numberOfRecents; @end
@implementation MedusaSettings @end
@interface SBMedusaDomain : NSObject @end
@implementation SBMedusaDomain + (id)rootSettings { static MedusaSettings *s; if (!s) { s = [MedusaSettings new]; s.numberOfRecents = 3; } return s; } @end

static Model *gModel; static SugView *gView; static NSMutableArray *gKeep;
static void between(void) {
    if (!gBetween || !gModel || gLock) return;
    gLock = YES; for (int i = 0; i < gBetween; i++) [gModel open:[NSString stringWithFormat:@"new%d", gApp++]]; gLock = NO;
}
#define SEND(...) ((uint64_t (*)(uint64_t, SEL, uint64_t, uint64_t, uint64_t, uint64_t))objc_msgSend)(__VA_ARGS__)
static bool r_is_objc_ptr(uint64_t p) { return p > 4096; }
static uint64_t r_class(const char *n) { return (uint64_t)(__bridge void *)objc_getClass(n); }
static bool r_responds(uint64_t o, const char *s) { return [(__bridge id)(void *)o respondsToSelector:sel_registerName(s)]; }
static bool r_last_main_ok(void) { return true; }
static bool r_last_call_ok(void) { return true; }
static uint64_t r_msg2(uint64_t o, const char *s, uint64_t a, uint64_t b, uint64_t c, uint64_t d) {
    if (!o) return 0;
    uint64_t r = SEND(o, sel_registerName(s), a, b, c, d);
    if (strncmp(s, "copy", 4) && r > 4096 && strcmp(s, "count") && strcmp(s, "integerValue")) {
        const char *t = method_getTypeEncoding(class_getInstanceMethod(object_getClass((__bridge id)(void *)o), sel_registerName(s)));
        if (t && *t == '@') [gKeep addObject:(__bridge id)(void *)r];
    }
    return r;
}
static uint64_t r_msg2_main(uint64_t o, const char *s, uint64_t a, uint64_t b, uint64_t c, uint64_t d) { uint64_t r = r_msg2(o, s, a, b, c, d); between(); return r; }
static uint64_t r_msg2_main_retained(uint64_t o, const char *s) { uint64_t r = r_msg2_main(o, s, 0, 0, 0, 0); if (r) CFRetain((void *)r); return r; }
static void r_release(uint64_t o) { CFRelease((void *)o); }
static uint64_t r_nsstr_retained(const char *s) { return (uint64_t)CFBridgingRetain(@(s)); }
static uint64_t r_alloc_str(const char *s) { return (uint64_t)strdup(s); }
static void r_free(uint64_t p) { free((void *)p); }
static uint64_t r_dlsym_call(int t, const char *n, uint64_t a, uint64_t b, uint64_t c, uint64_t d, uint64_t e, uint64_t f, uint64_t g, uint64_t h) {
    return ((uint64_t (*)(uint64_t, uint64_t))dlsym(RTLD_DEFAULT, n))(a, b);
}
static uint64_t r_ivar_value(uint64_t o, const char *n) { id x = (__bridge id)(void *)o; return *(uint64_t *)(o + ivar_getOffset(class_getInstanceVariable([x class], n))); }
static bool r_msg2_main_struct_ret(uint64_t o, const char *s, void *out, size_t n, const void *a, size_t as, const void *b, size_t bs, const void *c, size_t cs, const void *d, size_t ds) {
    uint64_t r = SEND(o, sel_registerName(s), 0, 0, 0, 0); memcpy(out, &r, n); between(); return true;
}
static uint64_t r_msg2_main_raw(uint64_t o, const char *s, const void *a, size_t as, const void *b, size_t bs, const void *c, size_t cs, const void *d, size_t ds) {
    uint64_t v = 0; memcpy(&v, a, as); SEND(o, sel_registerName(s), v, 0, 0, 0); between(); return 0;
}
static uint64_t remote_read64(uint64_t a) { return *(uint64_t *)a; }
static bool remote_write64(uint64_t a, uint64_t v) { *(uint64_t *)a = v; between(); return true; }
static void log_user(const char *f, ...) {}

#include "dock_recents.inc"

static void make(int stock) {
    gModel = nil; gKeep = [NSMutableArray array];
    Model *m = [Model new]; m.recentsController = [Recents new]; m.floatingDockDefaults = [FloatDefaults new];
    m.floatingDockDefaults.recentsEnabled = m.floatingDockDefaults.appLibraryEnabled = YES;
    m->_maxSuggestions = m.recentsController->_maxDisplayItems = stock;
    m.recentsController->_recentDisplayItems = [NSMutableOrderedSet orderedSet];
    m->_currentRecentDisplayItemsSortedByRecency = [NSMutableOrderedSet orderedSet];
    gView = [SugView new]; gView->_numberOfRecents = stock; gView.suggestionsModel = m;
    gView.suggestionsIconListModel = [Icons new]; gView.suggestionsIconListModel.gridSize = (Grid){ stock, 1 };
    Thing *scene = [Thing new], *controller = [Thing new], *view = [Thing new];
    view.suggestionsViewController = gView; controller.floatingDockViewController = view; scene.floatingDockController = controller;
    UIApplication.sharedApplication.connectedScenes = [NSSet setWithObjects:scene, [Thing new], nil];
    gModel = m;
}
static void check(int n) {
    assert(gModel->_maxSuggestions == n && gModel.recentsController->_maxDisplayItems == n && gView->_numberOfRecents == n);
    assert(gView.suggestionsIconListModel.gridSize.columns == n && gView.suggestionsIconListModel.gridSize.rows == 1);
    int b = gBetween; gBetween = 0;
    for (int i = 0; i < 12; i++) [gModel open:[NSString stringWithFormat:@"after%d", i]];
    assert(gModel->_currentRecentDisplayItemsSortedByRecency.count == n);
    gBetween = b;
}
int main(void) { @autoreleasepool {
    [NSUserDefaults.standardUserDefaults removeObjectForKey:kDRSwitchesBefore];
    for (int busy = 0; busy < 2; busy++) for (int from = 1; from <= 8; from++) for (int to = 1; to <= 8; to++) @autoreleasepool {
        make(3); gBetween = 0; assert(dockrecents_apply_in_session(from, true, true)); check(from);
        id newest = gModel->_currentRecentDisplayItemsSortedByRecency.firstObject;
        gBetween = busy;
        bool ok = dockrecents_apply_in_session(to, true, true);
        gBetween = 0;
        if (!busy) { assert(ok); assert([gModel->_currentRecentDisplayItemsSortedByRecency.firstObject isEqual:newest]); check(to); }
        // Opening an app after each step may stop a change, never crash or half-lower it.
        else { if (ok) check(to); else assert(dockrecents_apply_in_session(to, true, true)), check(to); }
        assert(gAsserts == 0);
    }
    make(3); assert(dockrecents_apply_in_session(99, true, true)); check(8);
    // The assertion is real: the maximum alone, below a full list, trips it.
    gModel->_maxSuggestions = 3; [gModel open:@"x"]; assert(gAsserts == 1); gAsserts = 0;

    // Switches: remembered once, put back, forgotten.
    make(3); assert(!dockrecents_has_state());
    assert(dockrecents_apply_in_session(5, false, false)); assert(dockrecents_has_state());
    assert(dockrecents_apply_in_session(5, false, true));
    assert(!gModel.floatingDockDefaults.recentsEnabled && gModel.floatingDockDefaults.appLibraryEnabled);
    assert(dockrecents_stop_in_session()); assert(!dockrecents_has_state());
    assert(gModel.floatingDockDefaults.recentsEnabled && gModel.floatingDockDefaults.appLibraryEnabled); check(3);

    // Another layout: nothing is written.
    make(3); gModel->_maxSuggestions = 1000; assert(!dockrecents_apply_in_session(5, true, true)); assert(gModel->_maxSuggestions == 1000);

    // No iPad-style Dock.
    make(3); dockrecents_apply_in_session(5, true, false); UIApplication.sharedApplication.connectedScenes = [NSSet setWithObject:[Thing new]];
    assert(!dockrecents_apply_in_session(5, true, true));
    assert(dockrecents_stop_in_session() && !dockrecents_has_state());
    puts("ok");
} return 0; }
