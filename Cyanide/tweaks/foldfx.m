//
//  foldfx.m
//  Cyanide
//
//  Copyright (C) 2026 George Barnes (ossieandco), https://github.com/ossieandco
//  Part of Cyanide, licensed under AGPL-3.0. See LICENSE.
//
//  See foldfx.h, and cylinder.m for how the lists of NSInvocations work.
//
//  Every visible icon has an animation of what the effect does to it, from "flat"
//  (time 0) to "about to close" (time 1), far away from any time Cylinder uses. While
//  the phone is folded the pages are stopped and shown at the time that belongs to
//  the hinge's angle:
//
//    tick    whenever SpringBoard updates its screen, from a UIUpdateLink that asks
//            for no updates itself. The hinge's angle is among the scene's settings,
//            so each new one brings a tick. Looks whether the angle has changed.
//    moved   it has: notes the angle, orders `still` anew and, the first time, begins
//    begin   gives the icons that are on the screen the animation for where they are,
//            stops the pages and asks for a tick every frame
//    step    every frame: goes a part of the way to where the hinge says, so the steps
//            of the sensor don't show, and shows that time
//    still   the hinge has rested for a moment: every icon goes home, so that a half
//            open phone can be used (touches always go to where an icon belongs)
//    end     all are home: lets the pages go on and stops asking for frames
//
//  iOS draws an effect of its own over the screen that is closing. Its settings are an
//  object SpringBoard keeps (SBDeviceContinuousFoldInteractionSettings); all of it can
//  be switched off but the fade to black at the end, which hides the change of screens.
//

#import "foldfx.h"
#import "foldfx_effects.h"
#import "cylinder_build.h"
#import "remote_objc.h"
#import "../LogTextView.h"
#import "../TaskRop/RemoteCall.h"

#import <QuartzCore/QuartzCore.h>
#import <UIKit/UIKit.h>
#import <stdio.h>
#import <sys/sysctl.h>

#define FOLD_ANIM   "cyanideFold"
#define FOLD_KEY    "foldKey"       // on an icon: which animation it has
#define FOLD_SMOOTH "foldSmooth"
#define FOLD_HINGE  "foldHinge"
// The pages' clock shows FOLD_TIME + FOLD_LENGTH * (0 to 1). Cylinder's times end far
// below, and FOLD_REST, for a page that isn't stopped, is later: see CYL_REST_TIME.
#define FOLD_TIME   9.0e6
#define FOLD_LENGTH 1000.0
#define FOLD_REST   1.0e7
_Static_assert(FOLD_TIME + 2 * FOLD_LENGTH < FOLD_REST, "a fold comes before the rest");
#define FOLD_STEPS  36
#define FOLD_LOOP_DOUBLINGS 7
#define FOLD_STILL_DELAY 0.35

enum { S_KEEP, S_LINK, S_STILL, S_SLABS, S_COUNT };

bool foldfx_supported(void)
{
    static bool folds;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        char machine[32] = {0};
        size_t size = sizeof(machine) - 1;
        folds = sysctlbyname("hw.machine", machine, &size, NULL, 0) == 0 && strcmp(machine, "iPhone19,4") == 0;
    });
    return folds;
}

NSArray<NSString *> *foldfx_all_effects(void)
{
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (int i = 0; i < FOLD_COUNT; i++) [names addObject:@(kFoldEffects[i].name)];
    return names;
}

static int fold_index(NSString *effect)
{
    const NSUInteger i = [foldfx_all_effects() indexOfObject:effect ?: @""];
    return i == NSNotFound ? 0 : (int)i;
}

NSString *foldfx_effect_about(NSString *effect) { return @(kFoldEffects[fold_index(effect)].about); }

#pragma mark - Baking

// Where the hinge is on a screen.
typedef struct {
    double x, y;        // a point on it, and the middle along it
    bool upright;       // it runs from top to bottom
    bool atEdge;        // of the outer screen; on the inner one it is in the middle
    double width, height;
} FoldScreen;

// `frame` is on the screen. Nil if the effect leaves it alone.
static CAAnimation *fold_animation(int effect, CGRect frame, double column, const FoldScreen *screen, bool slab)
{
    const double x = CGRectGetMidX(frame) - screen->x, y = CGRectGetMidY(frame) - screen->y;
    FoldPlace place = {
        .a = screen->upright ? x : y, .b = screen->upright ? y : -x,
        .w = screen->upright ? frame.size.width : frame.size.height, .h = screen->upright ? frame.size.height : frame.size.width,
        .column = column,
    };
    place.halfA = (screen->upright ? screen->width : screen->height) / (screen->atEdge ? 1 : 2);
    place.halfB = (screen->upright ? screen->height : screen->width) / 2;
    // The effects are made for a hinge that is upright. For one that isn't, the
    // screen is turned, moved, and turned back.
    const CATransform3D turn = CATransform3DMakeRotation(-M_PI_2, 0, 0, 1), back = CATransform3DMakeRotation(M_PI_2, 0, 0, 1);
    NSMutableArray *moves = [NSMutableArray array], *fades = [NSMutableArray array];
    bool fade = false;
    for (int i = 0; i <= FOLD_STEPS; i++) {
        double alpha = 1;
        CATransform3D t = fold_transform(effect, (double)i / FOLD_STEPS, &place, &alpha);
        if (!screen->upright) t = CATransform3DConcat(CATransform3DConcat(turn, t), back);
        // Seen flat, as the icon is drawn: Core Animation blends no perspective that
        // has another scale. What is left of the depth decides what covers what.
        if (t.m44 > 0.05) for (int k = 0; k < 16; k++) ((CGFloat *)&t)[k] /= t.m44;
        else { t = CATransform3DIdentity; alpha = 0; }
        t.m13 = t.m23 = 0; t.m33 = 1; t.m44 = 1;
        if (slab) t.m43 = 0;   // it has to stay on top of the sheet that blurs the pages
        [moves addObject:[NSValue valueWithCATransform3D:t]];
        [fades addObject:@(alpha)];
        fade = fade || alpha < 0.995;
    }
    NSMutableArray<CAKeyframeAnimation *> *parts = [NSMutableArray array];
    CAKeyframeAnimation *move = [CAKeyframeAnimation animationWithKeyPath:@"transform"];
    move.values = moves;
    move.additive = YES;       // on top of whatever scale SpringBoard gave the icon
    [parts addObject:move];
    if (fade) {
        CAKeyframeAnimation *see = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
        see.values = fades;
        [parts addObject:see];
    }
    CAAnimationGroup *group = [CAAnimationGroup animation];
    for (CAKeyframeAnimation *part in parts) { part.duration = FOLD_LENGTH; part.fillMode = kCAFillModeForwards; }
    group.animations = parts;
    group.beginTime = FOLD_TIME - 1;
    group.duration = FOLD_LENGTH * 1.1;
    group.removedOnCompletion = NO;
    for (CAKeyframeAnimation *part in parts) part.beginTime = 1;
    return group;
}

// Where the middle of a page is on the screen. If that couldn't be read: of the Duo's
// two, SpringBoard puts the right one nearer to the hinge, to make room for the Dock.
static double fold_middle(const CylLayout *layout, int place)
{
    if (place < 4 && layout->middle[place] > 0) return layout->middle[place];
    return layout->visible == 2 && place == 1 ? 0.6646 * layout->screenWidth : (place + 0.5) * layout->step;
}

// {key: animation}. Icons are told apart by which place on the screen their page has
// and where they are on it; what is next to the pages (widgets on the left, the App
// Library) moves in one piece and has -1 minus the place.
static NSDictionary<NSNumber *, CAAnimation *> *fold_bake(int effect, const CylLayout *layout,
                                                          NSDictionary<NSNumber *, NSArray<NSValue *> *> *pages, const FoldScreen *screen)
{
    NSMutableSet<NSValue *> *frames = [NSMutableSet set];
    for (NSArray<NSValue *> *icons in pages.allValues) [frames addObjectsFromArray:icons];
    const CylGeometry *g = &layout->geometry;
    const double column = screen->upright && fabs(g->cellPitch.width) > 20 ? fabs(g->cellPitch.width)
        : !screen->upright && g->cellPitch.height > 20 ? g->cellPitch.height : 88;
    const long first = CYL_SLOT_PAGES * layout->slot;
    NSMutableDictionary<NSNumber *, CAAnimation *> *table = [NSMutableDictionary dictionary];
    for (int place = 0; place < layout->visible; place++) {
        const double left = fold_middle(layout, place) - layout->pageWidth / 2;
        for (NSValue *frame in frames) {
            const CGRect icon = frame.CGRectValue;
            table[@(cyl_key(CGRectGetMidX(icon), CGRectGetMidY(icon), place + first))] =
                fold_animation(effect, CGRectOffset(icon, left, 0), column, screen, false);
        }
        table[@((double)(-1 - place - first))] =
            fold_animation(effect, CGRectMake(place * layout->step, 0, layout->step, g->page.height), column, screen, true);
    }
    return table;
}

#pragma mark - iOS's own effect

static uint64_t fold_apple_settings(void)
{
    uint64_t domain = r_class("SBDeviceContinuousFoldInteractionDomain");
    return r_is_objc_ptr(domain) && r_responds(domain, "rootSettings") ? cyl_main(domain, "rootSettings", 0, 0) : 0;
}

// Switches everything but the fade to black. False if this iOS has it differently.
static bool fold_set_apple(const CylHome *homes, int count, bool on)
{
    uint64_t settings = fold_apple_settings();
    if (!r_is_objc_ptr(settings)) return on;
    static const char *const parts[] = {
        "blurEffectEnabled", "perspectiveTransformEnabled", "dimmingEnabled",
        "seamDimEnabled", "coneDimEnabled", "cylinderDimEnabled",
    };
    uint64_t value = cyl_number(on ? 1 : 0);
    int set = 0;
    for (size_t i = 0; i < sizeof(parts) / sizeof(parts[0]); i++) {
        char setter[64];
        snprintf(setter, sizeof(setter), "set%c%s:", parts[i][0] - 32, parts[i] + 1);
        if (r_responds(settings, setter) && cyl_set(settings, parts[i], value)) set++;
    }
    // Each screen has a controller that looks at them only when it is told to.
    int told = 0;
    for (int i = 0; i < count; i++) {
        uint64_t window = r_responds(homes[i].folderView, "window") ? cyl_main(homes[i].folderView, "window", 0, 0) : 0;
        uint64_t scene = cyl_main(window, "windowScene", 0, 0);
        uint64_t controller = r_responds(scene, "continuousFoldController") ? cyl_main(scene, "continuousFoldController", 0, 0) : 0;
        uint64_t view = r_is_objc_ptr(controller) ? cyl_get(controller, "_effectViewController") : 0;
        if (!r_is_objc_ptr(view) || !r_responds(view, "_applyEffectSettings")) continue;
        cyl_main(view, "_applyEffectSettings", 0, 0);
        if (r_last_main_ok()) told++;
    }
    printf("[PLSDONTCRACK] iOS's own effect %s: %d setting(s), %d screen(s)\n", on ? "on" : "off", set, told);
    return on || (set > 0 && told > 0);
}

#pragma mark - Install / remove

static uint64_t fold_state(const CylHome *home, int slot)
{
    return cyl_get(home->layer, cyl_in_slot(@"foldState", slot).UTF8String);
}

// The object that knows the hinge's angle. Only the inner screen's scene has it.
static uint64_t fold_hinge(const CylHome *homes, int count)
{
    for (int i = 0; i < count; i++) {
        uint64_t scene = cyl_main(cyl_main(homes[i].folderView, "window", 0, 0), "windowScene", 0, 0);
        uint64_t inner = r_responds(scene, "_FBSScene") ? cyl_main(scene, "_FBSScene", 0, 0) : 0;
        uint64_t hinge = r_responds(inner, "ui_hingeStateClientComponent") ? cyl_main(inner, "ui_hingeStateClientComponent", 0, 0) : 0;
        if (r_responds(hinge, "sceneHingeState") && r_is_objc_ptr(cyl_main(hinge, "sceneHingeState", 0, 0))) return hinge;
    }
    return 0;
}

static bool fold_remove_slot(const CylHome *home, int slot)
{
    uint64_t state = fold_state(home, slot);
    if (!state) return true;
    if (cyl_send(state, "count", 0, 0) < S_COUNT) return false;
    uint64_t item[S_COUNT];
    for (int i = 0; i < S_COUNT; i++) item[i] = cyl_send(state, "objectAtIndex:", (uint64_t)i, 0);
    cyl_main(item[S_LINK], "setEnabled:", 0, 0);
    bool ok = r_last_main_ok();
    cyl_main(r_class("NSObject"), "cancelPreviousPerformRequestsWithTarget:", item[S_STILL], 0);
    ok = ok && r_last_main_ok();
    if (!ok) return false;

    uint64_t lists = cyl_main(home->folderView, "iconListViews", 0, 0);
    uint64_t pages = cyl_get(lists, "layer"), slabs = item[S_SLABS];
    uint64_t name = r_nsstr_retained(FOLD_ANIM), remove = r_sel("removeAnimationForKey:");
    uint64_t rest = cyl_number(FOLD_REST), one = cyl_number(1);
    const uint64_t groups[2] = { pages, slabs };
    for (int i = 0; i < 2; i++) {
        if (!r_is_objc_ptr(groups[i])) continue;
        ok = cyl_set(groups[i], "timeOffset", rest) && cyl_set(groups[i], "speed", one) && ok;
        cyl_main(groups[i], "makeObjectsPerformSelector:withObject:", remove, name);
        cyl_set(groups[i], FOLD_KEY, 0);
    }
    uint64_t path = r_nsstr_retained("@unionOfArrays.sublayers");
    uint64_t icons = cyl_main(cyl_filtered(pages, "sublayers != nil"), "valueForKeyPath:", path, 0);
    if (r_is_objc_ptr(icons)) {
        cyl_main(icons, "makeObjectsPerformSelector:withObject:", remove, name);
        cyl_set(icons, FOLD_KEY, 0);
        cyl_roughen(icons, FOLD_SMOOTH);
    }
    if (r_is_objc_ptr(path)) r_release(path);
    if (r_is_objc_ptr(name)) r_release(name);
    static const char *const keys[] = {
        "foldTable", "foldPages", "foldSlabs", "foldTodo", "foldLoop", "foldMoved", "foldBegin", "foldStep", "foldEnd",
        "foldNone", "foldOn", "foldAngle", "foldShown", "foldStill", "foldBase", "foldState",
    };
    for (size_t i = 0; i < sizeof(keys) / sizeof(keys[0]); i++) ok = cyl_set_in_slot(home->layer, keys[i], slot, 0) && ok;
    return ok;
}

static bool fold_remove(const CylHome *home)
{
    bool ok = true;
    for (int slot = 0; slot < CYL_SLOTS; slot++) ok = fold_remove_slot(home, slot) && ok;
    if (ok) cyl_set(home->layer, FOLD_HINGE, 0);
    return ok;
}

// What a list does: [layer setValue:<format on the scroll layer> forKey:key].
static void fold_add_note(CylBuild *b, uint64_t list, uint64_t layer, NSString *format, const char *key)
{
    cyl_add_result(b, list, cyl_eval(b, format, layer), C_X);
    uint64_t set = cyl_inv(b, layer, "setValue:forKey:", "v@:@@", 0, cyl_string(b, key));
    cyl_add_load(b, list, set, 2, C_X);
    cyl_add(b, list, set);
}

// [group setValue:number forKey:key], a group being all pages or all that is beside.
static void fold_add_set(CylBuild *b, uint64_t list, const uint64_t groups[2], uint64_t number, const char *key)
{
    for (int i = 0; i < 2; i++) cyl_add(b, list, cyl_inv(b, groups[i], "setValue:forKey:", "v@:@@", number, cyl_string(b, key)));
}

static bool fold_install(const CylHome *home, NSDictionary *table, const CylLayout *layout, const FoldScreen *screen,
                         uint64_t hinge)
{
    CylBuild build = { .slot = layout->slot }, *b = &build;
    const uint64_t layer = home->layer;
    uint64_t linkClass = r_class("UIUpdateLink"), phaseClass = r_class("UIUpdateActionPhase");
    if (!r_is_objc_ptr(linkClass) || !r_responds(linkClass, "updateLinkForView:")) return false;
    b->keep = cyl_send(r_class("NSMutableArray"), "new", 0, 0);
    b->cells = cyl_calloc(8 * (C_COUNT + 1));
    b->invoke = r_sel("invoke");
    if (!r_is_objc_ptr(b->keep) || !b->cells || !b->invoke) return false;
    b->none = cyl_keep(b, cyl_send(r_class("NSArray"), "array", 0, 0));
    uint64_t remoteTable = cyl_send_table(b, table);

    // --- what moves: the pages' layers, and what is beside them ---
    uint64_t lists = cyl_main(home->folderView, "iconListViews", 0, 0);
    uint64_t pages = cyl_keep(b, cyl_get(lists, "layer"));
    uint64_t beside = cyl_filtered(cyl_main(home->scrollView, "subviews", 0, 0), "class.description CONTAINS 'LayoutWrapperView'");
    uint64_t slabs = cyl_keep(b, r_is_objc_ptr(beside) ? cyl_get(beside, "layer") : b->none);
    const uint64_t groups[2] = { pages, slabs };

    NSString *hingeAngle = @FOLD_HINGE ".sceneHingeState.angleDegrees";
    // How far folded: 0 when flat, 1 a little before the screens change. The outer
    // screen is the other way around, it is in place while the phone is closed.
    NSString *folded = screen->atEdge
        ? [NSString stringWithFormat:@"TERNARY(%@ < 4, 0, TERNARY(%@ > 80, 1, (%@ - 4) / 76.0))", hingeAngle, hingeAngle, hingeAngle]
        : [NSString stringWithFormat:@"TERNARY(%@ > 174, 0, TERNARY(%@ < 34, 1, (174 - %@) / 140.0))", hingeAngle, hingeAngle, hingeAngle];
    NSString *fits = [NSString stringWithFormat:@"bounds.#size.width > %.6f AND bounds.#size.width < %.6f",
                      layout->screenWidth - 0.5, layout->screenWidth + 0.5];

    uint64_t animName = cyl_string(b, FOLD_ANIM), boundKey = cyl_string(b, FOLD_KEY);
    // --- loop: give the next layer in `todo` its animation (as in cylinder.m) ---
    NSString *(^keyOf)(NSString *) = ^(NSString *l) {
        const double first = CYL_SLOT_PAGES * layout->slot;
        return [NSString stringWithFormat:
            @"TERNARY(%@superlayer.foldTable != nil, 0 - 1 - floor:((%@position.x - %@superlayer.bounds.origin.x) / %.6f) - %.1f, "
             "floor:(%@position.x + 0.25) + 4096.0 * floor:(%@position.y + 0.25) + 16777216.0 * "
             "(floor:((%@superlayer.position.x - %@superlayer.superlayer.bounds.origin.x) / %.6f) + %.1f))",
            l, l, l, layout->step, first, l, l, l, l, layout->step, first];
    };
    uint64_t one = cyl_list(b), next = cyl_inv(b, 0, "nextObject", "@@:", 0, 0);
    cyl_add_result(b, one, next, C_LAYER);
    uint64_t key = cyl_eval(b, [NSString stringWithFormat:@"TERNARY(SELF != nil, %@, nil)", keyOf(@"")], 0);
    cyl_add_load(b, one, key, 2, C_LAYER);
    cyl_add_result(b, one, key, C_KEY);
    uint64_t lookup = cyl_inv(b, remoteTable, "objectForKey:", "@@:@", 0, 0);
    cyl_add_load(b, one, lookup, 2, C_KEY);
    cyl_add_result(b, one, lookup, C_ANIM);
    uint64_t add = cyl_inv(b, 0, "addAnimation:forKey:", "v@:@@", 0, animName);
    cyl_add_load(b, one, add, 0, C_LAYER);
    cyl_add_load(b, one, add, 2, C_ANIM);
    cyl_add(b, one, add);
    uint64_t mark = cyl_inv(b, 0, "setValue:forKey:", "v@:@@", 0, boundKey);
    cyl_add_load(b, one, mark, 0, C_LAYER);
    cyl_add_load(b, one, mark, 2, C_KEY);
    cyl_add(b, one, mark);
    uint64_t many = one;
    for (int i = 0; i < FOLD_LOOP_DOUBLINGS && !b->failed; i++)
        many = cyl_keep(b, cyl_send(many, "arrayByAddingObjectsFromArray:", many, 0));
    uint64_t loop = cyl_list(b), enumerate = cyl_inv(b, 0, "objectEnumerator", "@@:", 0, 0);
    cyl_add_load(b, loop, enumerate, 0, C_TODO);
    cyl_add_result(b, loop, enumerate, C_ENUM);
    cyl_add_load(b, loop, next, 0, C_ENUM);
    cyl_add(b, loop, cyl_run(b, many));

    // --- bind: icons and slabs on the screen that are new or somewhere else ---
    uint64_t bind = cyl_list(b), keepTodo = cyl_inv(b, layer, "setValue:forKey:", "v@:@@", 0, cyl_string(b, "foldTodo"));
    NSString *onScreen = [NSString stringWithFormat:@"$p.position.x > bounds.origin.x AND $p.position.x < bounds.origin.x + %.6f", layout->screenWidth];
    NSString *stale = [NSString stringWithFormat:
        @"($l.%s != %@ OR FUNCTION($l, 'animationForKey:', '%s') == nil) AND FUNCTION(foldTable, 'objectForKey:', %@) != nil",
        FOLD_KEY, keyOf(@"$l."), FOLD_ANIM, keyOf(@"$l.")];
    NSString *const which[2] = {
        [NSString stringWithFormat:@"SUBQUERY(SUBQUERY(foldPages, $p, $p.sublayers != nil AND %@).@unionOfArrays.sublayers, $l, %@)", onScreen, stale],
        [NSString stringWithFormat:@"SUBQUERY(SUBQUERY(foldSlabs, $p, %@), $l, %@)", onScreen, stale],
    };
    for (int i = 0; i < 2; i++) {
        cyl_add_result(b, bind, cyl_eval(b, which[i], layer), C_TODO);
        cyl_add_load(b, bind, keepTodo, 2, C_TODO);
        cyl_add(b, bind, keepTodo);
        cyl_add_if(b, bind, layer, @"foldTodo != foldNone", "foldLoop");
    }

    uint64_t link = b->failed ? 0 : cyl_keep(b, cyl_main(linkClass, "updateLinkForView:", home->scrollView, 0));
    uint64_t phase = cyl_main(phaseClass, "beforeCATransactionCommit", 0, 0);
    if (!r_is_objc_ptr(phase)) b->failed = true;
    uint64_t numbers[2] = { cyl_keep(b, cyl_number(0)), cyl_keep(b, cyl_number(1)) };

    // --- end ---
    uint64_t end = cyl_list(b);
    fold_add_set(b, end, groups, cyl_keep(b, cyl_number(FOLD_REST)), "timeOffset");
    fold_add_set(b, end, groups, numbers[1], "speed");
    fold_add_note(b, end, layer, @"0", "foldOn");
    fold_add_note(b, end, layer, @"0", "foldShown");
    cyl_add(b, end, cyl_inv(b, link, "setRequiresContinuousUpdates:", "v@:B", 0, 0));

    // --- step ---
    uint64_t step = cyl_list(b);
    // Counted from where the phone was resting, if that was half open: from there the
    // icons set out in their places.
    NSString *aim = [NSString stringWithFormat:@"TERNARY(foldStill == 1, 0, TERNARY((%@) > foldBase, ((%@) - foldBase) / (1.0 - foldBase), 0))", folded, folded];
    fold_add_note(b, step, layer, [NSString stringWithFormat:
        @"TERNARY((%@) - foldShown < 0.004 AND foldShown - (%@) < 0.004, %@, foldShown + ((%@) - foldShown) * 0.28)", aim, aim, aim, aim], "foldShown");
    uint64_t time = cyl_eval(b, [NSString stringWithFormat:@"%.1f + %.1f * foldShown", FOLD_TIME, FOLD_LENGTH], layer);
    cyl_add_result(b, step, time, C_X);
    for (int i = 0; i < 2; i++) {
        uint64_t show = cyl_inv(b, groups[i], "setValue:forKey:", "v@:@@", 0, cyl_string(b, "timeOffset"));
        cyl_add_load(b, step, show, 2, C_X);
        cyl_add(b, step, show);
    }
    fold_add_set(b, step, groups, numbers[0], "speed");     // a swipe that just ended let them go
    cyl_add_if(b, step, layer, [NSString stringWithFormat:@"foldShown == 0 AND (foldStill == 1 OR (%@) == 0)", aim], "foldEnd");

    // --- begin ---
    uint64_t begin = cyl_list(b);
    cyl_add(b, begin, cyl_run(b, bind));
    cyl_add_smooth(b, begin, layer, "foldPages", FOLD_SMOOTH);
    // It starts in place, or far out if this screen only came on now.
    fold_add_note(b, begin, layer, [NSString stringWithFormat:@"TERNARY(foldBase == 0 AND (%@) > 0.45, %@, 0)", folded, folded], "foldShown");
    fold_add_set(b, begin, groups, cyl_keep(b, cyl_number(FOLD_TIME)), "timeOffset");
    fold_add_set(b, begin, groups, numbers[0], "speed");
    fold_add_note(b, begin, layer, @"1", "foldOn");
    cyl_add(b, begin, cyl_inv(b, link, "setRequiresContinuousUpdates:", "v@:B", 1, 0));

    // --- still, moved, tick ---
    uint64_t still = cyl_list(b), moved = cyl_list(b), tick = cyl_list(b);
    fold_add_note(b, still, layer, @"1", "foldStill");
    fold_add_note(b, still, layer, [NSString stringWithFormat:@"TERNARY((%@) < 0.8, %@, 0)", folded, folded], "foldBase");
    uint64_t rest = cyl_run(b, still);
    fold_add_note(b, moved, layer, hingeAngle, "foldAngle");
    fold_add_note(b, moved, layer, @"0", "foldStill");
    fold_add_note(b, moved, layer, [NSString stringWithFormat:@"TERNARY((%@) < foldBase, %@, foldBase)", folded, folded], "foldBase");
    cyl_add(b, moved, cyl_not_yet(b, rest));
    cyl_add(b, moved, cyl_later(b, rest, FOLD_STILL_DELAY));
    cyl_add_if(b, moved, layer, @"foldOn != 1", "foldBegin");
    // Not during a swipe: Cylinder may have the pages then.
    cyl_add_if(b, tick, layer, [NSString stringWithFormat:
        @"%@ AND " FOLD_HINGE ".sceneHingeState != nil AND delegate.dragging == 0 AND (%@ - foldAngle > 1 OR foldAngle - %@ > 1)", fits, hingeAngle, hingeAngle], "foldMoved");
    cyl_add_if(b, tick, layer, @"foldOn == 1", "foldStep");
    uint64_t run = cyl_run(b, tick);
    if (!b->failed) {
        cyl_main(link, "setEnabled:", 0, 0);
        r_msg2_main(link, "addActionToPhase:target:selector:", phase, run, b->invoke, 0);
        if (!r_last_main_ok()) b->failed = true;
    }

    const struct { const char *key; uint64_t value; } kept[] = {
        { "foldNone", b->none }, { "foldTable", remoteTable }, { "foldPages", pages }, { "foldSlabs", slabs }, { "foldLoop", loop },
        { "foldMoved", moved }, { "foldBegin", begin }, { "foldStep", step }, { "foldEnd", end },
        { "foldOn", numbers[0] }, { "foldShown", numbers[0] }, { "foldStill", numbers[1] }, { "foldBase", numbers[0] },
    };
    if (!b->failed && !cyl_set(layer, FOLD_HINGE, hinge)) b->failed = true;
    for (size_t i = 0; i < sizeof(kept) / sizeof(kept[0]) && !b->failed; i++)
        if (!cyl_set_in_slot(layer, kept[i].key, b->slot, kept[i].value)) b->failed = true;
    // The angle it has now is not a movement.
    uint64_t now = cyl_list(b);
    fold_add_note(b, now, layer, hingeAngle, "foldAngle");
    fold_add_note(b, now, layer, [NSString stringWithFormat:@"TERNARY((%@) < 0.8, %@, 0)", folded, folded], "foldBase");
    uint64_t note = cyl_run(b, now);
    if (!b->failed && !cyl_invoke(note)) b->failed = true;

    uint64_t bindOnce = cyl_run(b, bind);
    uint64_t state = b->failed ? 0 : cyl_send(r_class("NSMutableArray"), "new", 0, 0);
    const uint64_t items[S_COUNT] = { [S_KEEP] = b->keep, [S_LINK] = link, [S_STILL] = rest, [S_SLABS] = slabs };
    if (r_is_objc_ptr(state)) {
        for (int i = 0; i < S_COUNT; i++) cyl_send(state, "addObject:", items[i], 0);
        if (cyl_send(state, "count", 0, 0) != S_COUNT || !cyl_set_in_slot(layer, "foldState", b->slot, state)) b->failed = true;
        r_release(state);
    } else {
        b->failed = true;
    }
    r_release(b->keep);
    if (b->failed) {
        log_user("[PLSDONTCRACK] SpringBoard didn't accept the animations. Nothing changed.\n");
        for (size_t i = 0; i < sizeof(kept) / sizeof(kept[0]); i++) cyl_set_in_slot(layer, kept[i].key, layout->slot, 0);
        cyl_set_in_slot(layer, "foldState", layout->slot, 0);
        return false;
    }
    if (fabs(cyl_screen_width(home) - layout->screenWidth) < 1) cyl_invoke(bindOnce);     // so that the first fold has nothing to do
    cyl_main(link, "setEnabled:", 1, 0);
    if (r_last_main_ok()) return true;
    fold_remove_slot(home, layout->slot);
    return false;
}

static bool fold_apply_layout(int effect, const CylHome *home, uint64_t hinge, const CylLayout *layout,
                              NSDictionary<NSNumber *, NSArray<NSValue *> *> *pages)
{
    const double w = layout->screenWidth, h = layout->geometry.page.height;
    // The inner screen is about 7 by 5; the hinge crosses its longer side in the
    // middle. The outer one is small and has the hinge along its left edge.
    const bool inner = fmax(w, h) > 800;
    const FoldScreen screen = {
        .x = !inner ? 0 : w / 2, .y = h / 2, .upright = !inner || w > h, .atEdge = !inner, .width = w, .height = h,
    };
    NSDictionary *table = fold_bake(effect, layout, pages, &screen);
    printf("[PLSDONTCRACK] %s screen, %.0f x %.0f, %d page(s) at once, hinge %s, %lu animations\n", inner ? "inner" : "outer", w, h,
           layout->visible, screen.atEdge ? "at the edge" : screen.upright ? "upright" : "across", (unsigned long)table.count);
    return fold_install(home, table, layout, &screen, hinge);
}

static bool fold_apply_home(int effect, const CylHome *home, uint64_t hinge)
{
    if (!fold_remove(home)) {
        log_user("[PLSDONTCRACK] The previous effect couldn't be removed. Respring, then run again.\n");
        return false;
    }
    CylLayout layout, turned;
    NSMutableDictionary<NSNumber *, NSArray<NSValue *> *> *pages = [NSMutableDictionary dictionary], *turnedPages = [NSMutableDictionary dictionary];
    if (!cyl_read_layout(home, 0, &layout, pages, nil)) {
        log_user("[PLSDONTCRACK] The home screen's layout could not be read. Nothing changed.\n");
        return false;
    }
    if (cyl_read_turned(home, &layout, pages, 1, &turned, turnedPages, nil) && !fold_apply_layout(effect, home, hinge, &turned, turnedPages))
        log_user("[PLSDONTCRACK] On the inner screen the effect only works the way the phone is held now.\n");
    if (fold_apply_layout(effect, home, hinge, &layout, pages)) return true;
    fold_remove(home);
    return false;
}

bool foldfx_apply_in_session(NSString *effect, bool replaceApple)
{
    CylHome homes[8];
    const int count = cyl_find_homes(homes, 8);
    uint64_t hinge = fold_hinge(homes, count);
    if (!hinge) {
        log_user("[PLSDONTCRACK] No hinge found. PlsDontCrack is for the iPhone Duo; open it once, then run again.\n");
        return false;
    }
    const int index = fold_index(effect);
    int applied = 0;
    for (int i = 0; i < count; i++) if (fold_apply_home(index, &homes[i], hinge)) applied++;
    if (!applied) return false;
    if (applied < count) log_user("[PLSDONTCRACK] The effect was not taken by every home screen. Try again, or respring first.\n");
    if (!fold_set_apple(homes, count, !replaceApple))
        log_user("[PLSDONTCRACK] iOS's own fold effect couldn't be switched off here, so both are shown.\n");
    log_user("[PLSDONTCRACK] %s is on. Fold the phone on the home screen.\n", kFoldEffects[index].name);
    return true;
}

bool foldfx_stop_in_session(void)
{
    CylHome homes[8];
    const int count = cyl_find_homes(homes, 8);
    if (count == 0) return false;
    bool had = false, ok = true;
    for (int i = 0; i < count; i++) {
        for (int slot = 0; slot < CYL_SLOTS; slot++) had = had || fold_state(&homes[i], slot) != 0;
        if (!fold_remove(&homes[i])) ok = false;
    }
    if (had) fold_set_apple(homes, count, true);
    if (!ok) log_user("[PLSDONTCRACK] The effect couldn't be removed cleanly; a respring clears it.\n");
    else if (had) log_user("[PLSDONTCRACK] Folding looks as iOS makes it again.\n");
    return ok;
}

void foldfx_forget_remote_state(void)
{
    // Nothing is cached in Cyanide; the state lives on SpringBoard's own layers.
}
