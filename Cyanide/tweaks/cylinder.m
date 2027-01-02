//
//  cylinder.m
//  Cyanide
//
//  See cylinder.h.
//
//  The effect is worked out here, once, and sent to SpringBoard as ordinary
//  Core Animation keyframes. This approach, baking the effects to keyframes and
//  playing them inside SpringBoard with no code of ours there, comes from
//  ossieandco's Cylinder Live (lara-f2 pull request 238, AGPL-3.0), and the
//  SpringBoard side of this file is adapted from it: the tick, bind, wake and
//  settle lists described below, the table they look animations up in, and how
//  all of it is installed and removed. The effects are after Cylinder by Reed
//  Weichler and Ryan Nair, whose scripts cylinder_recorder.m runs.
//
//  Time is measured in points of scrolling, and is a screen (W) ahead of it. A page
//  whose left edge is at P has animations that begin at P and last 2W "seconds". iPhone Duo's inner
//  screen shows two pages and turns one at a time: there W is the distance
//  between pages, and a page rests in each half, so its animation has one more W
//  in the middle, for the turn that takes it across (cyl_cross). While the user swipes,
//  the page layers are stopped (speed 0) and their timeOffset is the scroll
//  view's bounds.origin.x + W. So a frame costs one small sum and one
//  setValue:forKey: on the page layers. Without the W, time would be negative while
//  the first page is pulled aside at the left end, and Core Animation doesn't draw
//  what is in a layer then: the page was empty until it sprang back.
//
//    tick    every frame of a swipe, from a UIUpdateLink, after the scroll view
//            moved and before the frame is committed, so it is never late
//    wake    a swipe begins: gives icons near the screen that are new or have
//            moved their animation, stops the page layers, turns the link on
//            Not while icons are being edited.
//    settle  a scroll ends: once the run loop is out of its tracking mode, and
//            if a page is in place then, lets the page layers run again and
//            turns the link off. Their clock is moved far past every baked
//            animation, so those do nothing at rest, whatever the uptime is.
//            Not at once: a quick flick begins and ends its drag in one event,
//            with the page still in place, and only then starts to move.
//    tidy    a moment after that, if no swipe has begun: looks at the icons of
//            every page, so a swipe has only its neighbours to look at. This
//            took most of a 120 Hz frame on a home screen with many pages.
//
//  Each of these is an NSArray of NSInvocations run with
//  -makeObjectsPerformSelector:@selector(invoke). They pass values through a
//  few malloc'd cells: -getReturnValue: writes one, -setArgument:atIndex: reads
//  it. Conditions pick which array runs. NSExpression only reads and compares.
//
//  A home screen that turns with the phone (the inner one of an iPhone Duo) has two
//  layouts. Each gets an installation of its own, that only runs while the scroll
//  view has the width it was made for; an icon is given its other animation when
//  the first swipe after a turn begins. The other layout is measured on spare page
//  views that are never shown.
//
//  Everything hangs off the scroll view's layer (CALayer keeps any key), so it
//  is found again after Cyanide restarts and goes away with SpringBoard.
//
//  Checked against SpringBoardHome of iOS 27.0.1 (24A446), and against what
//  changed in it, UIKitCore and QuartzCore from 27.0 beta 1 to 27.2.1: nothing
//  used here. Before 27.0 there is no -setIconVisibilityHandling:.
//

#import "cylinder.h"
#import "cylinder_build.h"
#import "cylinder_home.h"
#import "cylinder_recorder.h"
#import "remote_objc.h"
#import "../LogTextView.h"
#import "../TaskRop/RemoteCall.h"

#import <QuartzCore/QuartzCore.h>
#import <UIKit/UIKit.h>
#import <stdio.h>

// Pages with animations ready beyond the last one, for pages added later.
#define CYL_SPARE_PAGES 2
#define CYL_MAX_ANIMATIONS 2500
// Grids with more places than this only get the ones that are in use.
#define CYL_MAX_CELLS 120
// With more keyframes than this, they are made again less exactly.
#define CYL_MANY_KEYFRAMES 20000
// Layers one bind pass can handle; more are done by the next pass.
#define CYL_LOOP_DOUBLINGS 7
// Local time of the page layers at rest starts here, also once the tweak is off. It is
// later than any time an effect uses: SpringBoard starts animations of its own on the
// pages, by the clock of that moment, and one that began later than now never ends.
#define CYL_REST_TIME 1.0e7
// -[SBFolderView iconVisibilityHandling]: 2 keeps the icons of every page
// built. The default, 1, only builds the columns that are on screen.
#define CYL_ALL_PAGES_VISIBLE 2
#define CYL_CHUNK 16384
// Seconds from the end of a swipe to `tidy`. Longer than between swipes in a row: it
// has all pages to look at, and would hold up the start of the next one.
#define CYL_TIDY_DELAY 1.2
// With two home screens, only the one whose screen is on may have the icons of every
// page: with both, or with less than half a second between the one losing them and the
// other getting them, SpringBoard leaves widgets empty.
#define CYL_HANDOVER_DELAY 0.8
// How far behind everything else pages that move in 3D are kept.
#define CYL_BEHIND 3000.0
// Seconds from the end of a scroll to a look whether it is over.
#define CYL_SETTLE_DELAY 0.1
// How many layers deep an icon's edges are smoothed.
#define CYL_SMOOTH_DEPTH 6

// Animation key, and the keys on the scroll view's layer and icon layers.
#define CYL_ANIM   "cyanideCylinder"
#define CYL_STATE  "cylState"
#define CYL_KEY    "cylKey"      // on a bound layer: which animation it has
#define CYL_SMOOTH "cylSmooth"   // on an icon that was looked at: 1; on a layer that was changed: 2

// Places in the state array.
enum { S_KEEP, S_WAKE, S_START, S_SETTLE, S_LINK, S_HANDLING, S_TIDY, S_FINISH, S_LIT, S_DARK, S_AWAKE, S_COUNT };

// The second installation keeps its things under names of its own, except what is
// on the icons: they have one animation at a time.
NSString *cyl_in_slot(NSString *text, int slot)
{
    if (!slot) return text;
    static NSRegularExpression *names;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        names = [NSRegularExpression regularExpressionWithPattern:
            @"\\b(cyl(Table|Pages|Todo|Loop|Start|Stop|Tidy|Wake|WakeOnce|None|On|State)|"
             "fold(Table|Pages|Slabs|Todo|Loop|Moved|Begin|Step|End|None|On|State|Angle|Shown|Still|Base))\\b" options:0 error:nil];
    });
    return [names stringByReplacingMatchesInString:text options:0 range:NSMakeRange(0, text.length) withTemplate:@"$0Turned"];
}

// The effects in a setting, one per line, without any that don't exist.
static NSArray<NSString *> *cyl_chosen(NSString *setting)
{
    NSArray<NSString *> *all = cyl_all_effects();
    NSMutableArray<NSString *> *chosen = [NSMutableArray array];
    for (NSString *name in [setting componentsSeparatedByString:@"\n"])
        if ([all containsObject:name] && ![chosen containsObject:name]) [chosen addObject:name];
    return chosen.count ? chosen : @[all.firstObject];
}

NSString *cylinder_effect_summary(NSString *setting)
{
    NSMutableArray<NSString *> *titles = [NSMutableArray array];
    for (NSString *name in cyl_chosen(setting)) [titles addObject:cyl_effect_title(name)];
    return [titles componentsJoinedByString:@" + "];
}

#pragma mark - Baking

// Where a layer belongs in the table. Icon centres are whole thirds of a point;
// the quarter keeps them away from the rounding edge. Must match cyl_key_format.
double cyl_key(double x, double y, long page)
{
    return floor(x + 0.25) + 4096.0 * floor(y + 0.25) + 16777216.0 * page;
}

static NSString *cyl_key_format(NSString *l, double width, bool perIcon, int slot)
{
    const double first = CYL_SLOT_PAGES * slot;
    if (!perIcon) return [NSString stringWithFormat:@"(floor:(%@position.x / %.6f) + %.1f)", l, width, first];
    return [NSString stringWithFormat:
        @"(floor:(%@position.x + 0.25) + 4096.0 * floor:(%@position.y + 0.25) + 16777216.0 * (floor:(%@superlayer.position.x / %.6f) + %.1f))",
        l, l, l, width, first];
}

// Left to right, then top to bottom, as Cylinder numbers a page's icons. A
// widget comes where its top left corner is.
NSArray<NSValue *> *cyl_reading_order(NSArray<NSValue *> *icons)
{
    return [icons sortedArrayUsingComparator:^NSComparisonResult(NSValue *a, NSValue *b) {
        const CGPoint p = a.CGRectValue.origin, q = b.CGRectValue.origin;
        const long rowA = lround(p.y / 16), rowB = lround(q.y / 16);
        if (rowA != rowB) return rowA < rowB ? NSOrderedAscending : NSOrderedDescending;
        return p.x < q.x ? NSOrderedAscending : p.x > q.x ? NSOrderedDescending : NSOrderedSame;
    }];
}


// How far apart pages are, from where their middles are, and how many fit on
// the screen. False if that doesn't come out even, or a page isn't in place now:
// then nothing here would know when a swipe is over.
static bool cyl_read_steps(CylLayout *layout, NSArray<NSNumber *> *middles, double pageWidth, double scrolled)
{
    const double width = layout->screenWidth;
    layout->step = width;
    layout->visible = 1;
    double step = INFINITY;
    NSArray<NSNumber *> *sorted = [middles sortedArrayUsingSelector:@selector(compare:)];
    for (NSUInteger i = 1; i < sorted.count; i++) {
        const double gap = sorted[i].doubleValue - sorted[i - 1].doubleValue;
        if (gap > 50) step = fmin(step, gap);
    }
    if (!isfinite(step)) step = pageWidth;
    // One page to a screen: a turn is the screen's width.
    if (!(step > 50) || width / step < 1.4) return true;
    layout->step = step;
    layout->visible = (int)lround(width / step);
    const double off = scrolled / step - round(scrolled / step);
    return fabs(width - layout->visible * step) < 0.15 * step && fabs(off) < 0.001;
}

// What a page does while it crosses the screen from one place to the next. It has to
// begin and end in place, and should look like what the page that leaves and the one
// that comes in do meanwhile.
typedef enum {
    CylCrossBack,     // the first half of leaving, and back
    CylCrossLeave,    // all of leaving, if that ends in place: a full turn does
    CylCrossBoth,     // leaving, then coming in, if one ends as the other begins
} CylCrossing;

static id cyl_in_place(CAKeyframeAnimation *part)
{
    return part.additive ? [NSValue valueWithCATransform3D:CATransform3DIdentity] : @1;
}

// Between two values of an animation.
static id cyl_blend(id a, id b, double part)
{
    if ([a isKindOfClass:NSNumber.class]) return @([a doubleValue] + part * ([b doubleValue] - [a doubleValue]));
    const CATransform3D from = [a CATransform3DValue], to = [b CATransform3DValue];
    CATransform3D t = from;
    for (int i = 0; i < 16; i++)
        ((CGFloat *)&t)[i] = ((const CGFloat *)&from)[i] + part * (((const CGFloat *)&to)[i] - ((const CGFloat *)&from)[i]);
    return [NSValue valueWithCATransform3D:t];
}

static id cyl_value_at(CAKeyframeAnimation *part, double time)
{
    for (NSUInteger i = 1; i < part.keyTimes.count; i++) {
        const double from = part.keyTimes[i - 1].doubleValue, to = part.keyTimes[i].doubleValue;
        if (time <= to && to > from) return cyl_blend(part.values[i - 1], part.values[i], (time - from) / (to - from));
    }
    return part.values.lastObject;
}

// Whether two values look the same: within 3 points for a layer 200 wide.
static bool cyl_same(id a, id b)
{
    if ([a isKindOfClass:NSNumber.class]) return fabs([a doubleValue] - [b doubleValue]) < 0.03;
    const CATransform3D t[2] = { [a CATransform3DValue], [b CATransform3DValue] };
    for (int c = 0; c < 4; c++) {
        const double x = c & 1 ? 100 : -100, y = c & 2 ? 100 : -100;
        CGPoint at[2];
        for (int i = 0; i < 2; i++) {
            const double w = fmax(0.05, x * t[i].m14 + y * t[i].m24 + t[i].m44);
            at[i] = CGPointMake((x * t[i].m11 + y * t[i].m21 + t[i].m41) / w, (x * t[i].m12 + y * t[i].m22 + t[i].m42) / w);
        }
        if (hypot(at[0].x - at[1].x, at[0].y - at[1].y) > 3) return false;
    }
    return true;
}

static CylCrossing cyl_crossing(NSArray<CylTrack *> *tracks)
{
    bool leavesInPlace = true, goesRound = true, mirrored = true;
    for (CylTrack *track in tracks) {
        for (int i = 0; i < 2; i++) {
            CAKeyframeAnimation *part = i ? track.fade : track.move;
            if (!part) continue;
            id last = part.values.lastObject;
            leavesInPlace = leavesInPlace && cyl_same(last, cyl_in_place(part));
            goesRound = goesRound && cyl_same(last, part.values.firstObject) && (!i || [last doubleValue] > 0.5);
            mirrored = mirrored && cyl_same(cyl_value_at(part, 0.25), cyl_value_at(part, 0.75));
        }
    }
    return leavesInPlace ? CylCrossLeave : goesRound && !mirrored ? CylCrossBoth : CylCrossBack;
}

// Puts the turns that take a page across the screen between coming in and leaving.
static void cyl_cross(CAKeyframeAnimation *part, int visible, CylCrossing how)
{
    if (!part || visible < 2) return;
    // Coming in and leaving, each from 0 to 1. A cut in the middle belongs to both.
    NSMutableArray *in = [NSMutableArray array], *inTimes = [NSMutableArray array];
    NSMutableArray *out = [NSMutableArray array], *outTimes = [NSMutableArray array];
    for (NSUInteger i = 0; i < part.values.count; i++) {
        const double time = 2 * part.keyTimes[i].doubleValue;
        const bool leaves = time > 1 || (time == 1 && [inTimes.lastObject doubleValue] == 1);
        [leaves ? out : in addObject:part.values[i]];
        [leaves ? outTimes : inTimes addObject:@(leaves ? time - 1 : time)];
    }
    id rest = cyl_in_place(part), half = cyl_value_at(part, 0.75);
    NSMutableArray *values = [NSMutableArray array], *times = [NSMutableArray array];
    void (^add)(id, double) = ^(id value, double time) { [values addObject:value]; [times addObject:@(time / (visible + 1))]; };
    void (^addAll)(NSArray *, NSArray *, double, double) = ^(NSArray *some, NSArray *at, double from, double length) {
        for (NSUInteger i = 0; i < some.count; i++) add(some[i], from + length * [at[i] doubleValue]);
    };

    addAll(in, inTimes, 0, 1);
    add(rest, 1);
    for (int turn = 1; turn < visible; turn++) {
        if (how == CylCrossLeave) {
            addAll(out, outTimes, turn, 1);
        } else if (how == CylCrossBoth) {
            addAll(out, outTimes, turn, 0.5);
            addAll(in, inTimes, turn + 0.5, 0.5);
        } else {
            NSUInteger n = 0;
            while (n < out.count && [outTimes[n] doubleValue] < 0.5) n++;
            for (NSUInteger i = 0; i < n; i++) add(out[i], turn + [outTimes[i] doubleValue]);
            add(half, turn + 0.5);
            for (NSUInteger i = n; i-- > 0;) add(out[i], turn + 1 - [outTimes[i] doubleValue]);
        }
        add(rest, turn + 1);
    }
    addAll(out, outTimes, visible, 1);
    part.values = values;
    part.keyTimes = times;
}

// How far the pages' time is ahead of the scroll offset.
static double cyl_ahead(double w, int visible) { return visible * w; }

// One layer's animation, for the page number it is on.
static CAAnimation *cyl_animation(CylTrack *track, long page, double w, int visible)
{
    NSMutableArray<CAKeyframeAnimation *> *parts = [NSMutableArray array];
    if (track.move) [parts addObject:track.move];
    if (track.fade) [parts addObject:track.fade];
    if (!parts.count) return nil;
    for (CAKeyframeAnimation *part in parts) part.duration = (visible + 1) * w;
    CAAnimation *animation;
    if (parts.count == 1) {
        // Copied for its own beginTime, but with the same keyframes, so the
        // archive holds them once.
        CAKeyframeAnimation *copy = [parts[0] copy];
        copy.values = parts[0].values;
        copy.keyTimes = parts[0].keyTimes;
        animation = copy;
    } else {
        CAAnimationGroup *group = [CAAnimationGroup animation];
        group.animations = parts;
        group.duration = (visible + 1) * w;
        animation = group;
    }
    // Never exactly 0: Core Animation takes that for "now".
    animation.beginTime = (page - visible) * w + cyl_ahead(w, visible) + 0.001;
    animation.removedOnCompletion = NO;
    return animation;
}

static double cyl_key_of(NSValue *icon, long page)
{
    const CGRect frame = icon.CGRectValue;
    return cyl_key(CGRectGetMidX(frame), CGRectGetMidY(frame), page);
}

// Core Animation sorts layers by depth, and cuts them where they cross. Next to the
// pages are the App Library and the sheet that blurs the pages under it: a page that
// came nearer was sharp on top of that sheet, or half of it was. Nothing looks at the
// scroll view in perspective, so moving all pages back changes nothing else.
static void cyl_keep_behind(CAKeyframeAnimation *move)
{
    if (!move) return;
    NSMutableArray<NSValue *> *values = [NSMutableArray array];
    for (NSValue *value in move.values)
        [values addObject:[NSValue valueWithCATransform3D:CATransform3DConcat(value.CATransform3DValue, CATransform3DMakeTranslation(0, 0, -CYL_BEHIND))]];
    move.values = values;
}

// Runs the effects over a page. Icons are in the page's own coordinates; where it
// is narrower than its step, the scripts see it in the middle of one.
static CylRecording *cyl_record_page(NSArray<NSString *> *effects, CylLayout layout, NSArray<NSValue *> *icons,
                                     BOOL onIcons, NSString **problem)
{
    if (layout.inset != 0) {
        NSMutableArray<NSValue *> *moved = [NSMutableArray array];
        for (NSValue *icon in icons) [moved addObject:[NSValue valueWithCGRect:CGRectOffset(icon.CGRectValue, layout.inset, 0)]];
        icons = moved;
        layout.geometry.firstCell.x += layout.inset;
    }
    return cyl_record(effects, layout.geometry, icons, onIcons, problem);
}

static double cyl_middle(NSArray<NSNumber *> *values)
{
    return [values sortedArrayUsingSelector:@selector(compare:)][values.count / 2].doubleValue;
}

// The places of a grid that no icon is at: `cells` are where SpringBoard says an
// icon goes. The views aren't exactly there (a scaled icon's is bigger than what it
// shows), but all are off by the same, so the icons in `taken` tell how much. In the
// column and row of one of them, the exact place is theirs.
static NSArray<NSValue *> *cyl_free_places(NSArray<NSValue *> *cells, NSArray<NSValue *> *taken, CGSize size)
{
    if (!cells.count || !taken.count) return @[];
    NSMutableArray<NSNumber *> *right = [NSMutableArray array], *down = [NSMutableArray array];
    for (NSValue *icon in taken) {
        const CGPoint o = icon.CGRectValue.origin;
        CGPoint off = { INFINITY, INFINITY };
        for (NSValue *cell in cells) {
            const CGPoint d = { o.x - cell.CGPointValue.x, o.y - cell.CGPointValue.y };
            if (hypot(d.x, d.y) < hypot(off.x, off.y)) off = d;
        }
        [right addObject:@(off.x)];
        [down addObject:@(off.y)];
    }
    const double dx = cyl_middle(right), dy = cyl_middle(down);

    NSMutableArray<NSValue *> *found = [NSMutableArray array];
    for (NSValue *cell in cells) {
        const CGPoint place = { cell.CGPointValue.x + dx, cell.CGPointValue.y + dy };
        CGPoint at = place;
        bool isFree = true;
        for (NSValue *icon in taken) {
            const CGPoint other = icon.CGRectValue.origin;
            const bool column = fabs(other.x - place.x) < 2, row = fabs(other.y - place.y) < 2;
            if (column) at.x = other.x;
            if (row) at.y = other.y;
            if (column && row) isFree = false;
        }
        if (isFree) [found addObject:[NSValue valueWithCGRect:(CGRect){ at, size }]];
    }
    printf("[CYLINDER] %lu of %lu places are free on every page; icons are %.2f, %.2f off the grid\n",
           (unsigned long)found.count, (unsigned long)cells.count, dx, dy);
    return found;
}

// {key: animation} for every page and place, or nil and why. `pages` has the
// icons' frames for each page number, `cells` the origins of the grid's places,
// empty if not known. An effect can depend on all the icons of
// a page, so each page is recorded with its own; equal pages share one. A place
// that is free now gets what it does on a page with every place taken, for icons
// that are added later.
static NSDictionary<NSNumber *, CAAnimation *> *cyl_bake(NSArray<NSString *> *effects, CylLayout layout,
                                                         NSDictionary<NSNumber *, NSArray<NSValue *> *> *pages,
                                                         NSArray<NSValue *> *cells, bool *perIcon, bool *tilts, NSString **problem)
{
    const double w = layout.step;
    const int visible = layout.visible;
    const long first = CYL_SLOT_PAGES * layout.slot;
    // The places of plain icons: those of the most common size.
    NSCountedSet<NSValue *> *sizes = [NSCountedSet set];
    for (NSArray<NSValue *> *icons in pages.allValues)
        for (NSValue *icon in icons) [sizes addObject:[NSValue valueWithCGSize:icon.CGRectValue.size]];
    NSValue *usual = nil;
    for (NSValue *size in sizes) if (!usual || [sizes countForObject:size] > [sizes countForObject:usual]) usual = size;
    NSMutableDictionary<NSNumber *, NSValue *> *places = [NSMutableDictionary dictionary];
    for (NSArray<NSValue *> *icons in pages.allValues)
        for (NSValue *icon in icons)
            if (CGSizeEqualToSize(icon.CGRectValue.size, usual.CGSizeValue)) places[@(cyl_key_of(icon, 0))] = icon;
    // Also those that are free on every page, like a row nobody uses yet.
    NSArray<NSValue *> *unused = usual ? cyl_free_places(cells, places.allValues, usual.CGSizeValue) : @[];
    const long pageCount = layout.lastPage - layout.firstPage + 1 + CYL_SPARE_PAGES;
    // Each of these can take up to four keys, see below.
    if ((long)(places.count + 4 * unused.count) * pageCount > CYL_MAX_ANIMATIONS) unused = @[];
    for (NSValue *place in unused) places[@(cyl_key_of(place, 0))] = place;
    NSArray<NSValue *> *full = cyl_reading_order(places.allValues);

    NSArray<NSArray<NSValue *> *> *layouts = [NSSet setWithArray:pages.allValues].allObjects;
    CylRecording *whole = cyl_record_page(effects, layout, full, NO, problem);
    if (!whole) return nil;
    *perIcon = whole.icons != nil;
    *tilts = whole.tilts;

    NSMutableDictionary<NSNumber *, CAAnimation *> *table = [NSMutableDictionary dictionary];
    if (!*perIcon) {
        const CylCrossing how = whole.page ? cyl_crossing(@[whole.page]) : CylCrossBack;
        cyl_cross(whole.page.move, visible, how);
        cyl_cross(whole.page.fade, visible, how);
        cyl_keep_behind(whole.page.move);
        for (long page = layout.firstPage; page <= layout.lastPage + CYL_SPARE_PAGES; page++)
            table[@((double)(page + first))] = cyl_animation(whole.page, page, w, visible);
        return table;
    }

    __block NSString *failed = nil;
    NSMutableDictionary<NSArray *, CylRecording *> *recordings = [NSMutableDictionary dictionary];
    for (int attempt = 0; attempt < 2; attempt++) {
        CylLayout loose = layout;
        loose.geometry.looseness = attempt ? 4 : 1;
        if (attempt) whole = cyl_record_page(effects, loose, full, YES, &failed) ?: whole;
        dispatch_apply(layouts.count, DISPATCH_APPLY_AUTO, ^(size_t i) {
            NSString *why = nil;
            CylRecording *recording = cyl_record_page(effects, loose, layouts[i], YES, &why);
            @synchronized (recordings) {
                recordings[layouts[i]] = recording;
                if (!recording) failed = why;
            }
        });
        NSUInteger keyframes = whole.keyframes;
        for (CylRecording *recording in recordings.allValues) keyframes += recording.keyframes;
        printf("[CYLINDER] %lu different page(s), %lu keyframes\n", (unsigned long)layouts.count, (unsigned long)keyframes);
        if (failed || keyframes <= CYL_MANY_KEYFRAMES) break;
    }
    if (failed) { *problem = failed; return nil; }
    // All pages do the same.
    const CylCrossing how = cyl_crossing(whole.icons);
    for (CylRecording *recording in [recordings.allValues arrayByAddingObject:whole])
        for (CylTrack *track in recording.icons) { cyl_cross(track.move, visible, how); cyl_cross(track.fade, visible, how); }

    for (long page = layout.firstPage; page <= layout.lastPage + CYL_SPARE_PAGES; page++) {
        for (NSUInteger i = 0; i < full.count; i++)
            table[@(cyl_key_of(full[i], page + first))] = cyl_animation(whole.icons[i], page, w, visible);
        // Where nothing was yet, SpringBoard may round to the next pixel.
        for (NSValue *place in unused) {
            CAAnimation *animation = table[@(cyl_key_of(place, page + first))];
            for (int i = 0; i < 4; i++) {
                const CGRect moved = CGRectOffset(place.CGRectValue, i & 1 ? 0.5 : -0.5, i & 2 ? 0.5 : -0.5);
                NSNumber *key = @(cyl_key_of([NSValue valueWithCGRect:moved], page + first));
                if (!table[key]) table[key] = animation;
            }
        }
        NSArray<NSValue *> *icons = pages[@(page)];
        CylRecording *own = icons ? recordings[icons] : nil;
        for (NSUInteger i = 0; i < own.icons.count; i++)
            table[@(cyl_key_of(icons[i], page + first))] = cyl_animation(own.icons[i], page, w, visible);
    }
    return table;
}

#pragma mark - Remote basics

uint64_t cyl_send(uint64_t obj, const char *sel, uint64_t a0, uint64_t a1)
{
    return r_is_objc_ptr(obj) ? r_msg2(obj, sel, a0, a1, 0, 0) : 0;
}

uint64_t cyl_main(uint64_t obj, const char *sel, uint64_t a0, uint64_t a1)
{
    return r_is_objc_ptr(obj) ? r_msg2_main(obj, sel, a0, a1, 0, 0) : 0;
}

uint64_t cyl_calloc(size_t size)
{
    return r_dlsym_call(R_TIMEOUT, "calloc", 1, size, 0, 0, 0, 0, 0, 0);
}

// [obj sel:@"key"] or [obj sel:value forKey:@"key"], on the main thread.
uint64_t cyl_get(uint64_t obj, const char *key)
{
    uint64_t k = r_nsstr_retained(key);
    uint64_t v = r_is_objc_ptr(k) ? cyl_main(obj, "valueForKey:", k, 0) : 0;
    if (r_is_objc_ptr(k)) r_release(k);
    return r_is_objc_ptr(v) ? v : 0;
}

bool cyl_set(uint64_t obj, const char *key, uint64_t value)
{
    uint64_t k = r_nsstr_retained(key);
    if (!r_is_objc_ptr(k)) return false;
    cyl_main(obj, "setValue:forKey:", value, k);
    bool ok = r_last_main_ok();
    r_release(k);
    return ok;
}

uint64_t cyl_number(double value)
{
    // Strings avoid a floating point argument.
    char text[40];
    snprintf(text, sizeof(text), "%.17g", value);
    uint64_t s = r_nsstr_retained(text);
    uint64_t cls = r_class("NSDecimalNumber");
    uint64_t n = r_is_objc_ptr(s) ? cyl_send(cls, "decimalNumberWithString:", s, 0) : 0;
    if (r_is_objc_ptr(s)) r_release(s);
    return n;
}

#pragma mark - The home screen

static double cyl_scene_screen_height(uint64_t scene)
{
    if (!r_is_objc_ptr(scene) || !r_responds(scene, "screen")) return 0;
    uint64_t screen = cyl_main(scene, "screen", 0, 0);
    if (!r_is_objc_ptr(screen)) return 0;
    CGRect bounds = CGRectZero;
    if (!r_msg2_main_struct_ret(screen, "bounds", &bounds, sizeof(bounds),
                                NULL, 0, NULL, 0, NULL, 0, NULL, 0)) return 0;
    return bounds.size.height;
}

static bool cyl_home_from_folder_view(uint64_t folderView, double screenHeight, CylHome *home)
{
    memset(home, 0, sizeof(*home));
    if (!r_is_objc_ptr(folderView)) return false;
    static const char *const needed[] = {
        "scrollView", "iconListViews", "iconVisibilityHandling", "setIconVisibilityHandling:",
    };
    for (size_t i = 0; i < sizeof(needed) / sizeof(needed[0]); i++)
        if (!r_responds(folderView, needed[i])) return false;
    home->folderView = folderView;
    home->scrollView = cyl_main(folderView, "scrollView", 0, 0);
    home->layer = cyl_main(home->scrollView, "layer", 0, 0);
    home->screenHeight = screenHeight;
    return r_is_objc_ptr(home->scrollView) && r_is_objc_ptr(home->layer);
}

static bool cyl_home_from_manager(uint64_t manager, double screenHeight, CylHome *home)
{
    if (!r_is_objc_ptr(manager)) return false;
    uint64_t root = r_responds(manager, "rootFolderController")
        ? cyl_main(manager, "rootFolderController", 0, 0) : 0;
    if (!r_is_objc_ptr(root) && r_responds(manager, "_rootFolderController"))
        root = cyl_main(manager, "_rootFolderController", 0, 0);
    if (!r_is_objc_ptr(root) || !r_responds(root, "folderView")) return false;
    return cyl_home_from_folder_view(cyl_main(root, "folderView", 0, 0),
                                     screenHeight, home);
}

static bool cyl_home_from_controller(uint64_t controller, uint64_t scene, CylHome *home)
{
    if (!r_is_objc_ptr(controller)) return false;
    double screenHeight = cyl_scene_screen_height(scene);
    uint64_t manager = r_responds(controller, "iconManager")
        ? cyl_main(controller, "iconManager", 0, 0) : 0;
    if (cyl_home_from_manager(manager, screenHeight, home)) return true;

    if (r_responds(controller, "rootFolderController")) {
        uint64_t root = cyl_main(controller, "rootFolderController", 0, 0);
        if (r_is_objc_ptr(root) && r_responds(root, "folderView") &&
            cyl_home_from_folder_view(cyl_main(root, "folderView", 0, 0),
                                      screenHeight, home)) return true;
    }
    if (r_responds(controller, "folderView")) {
        return cyl_home_from_folder_view(cyl_main(controller, "folderView", 0, 0),
                                         screenHeight, home);
    }
    return false;
}

// iPhone Duo has one home screen per display scene. The old sharedInstance
// path only found the main display's controller. Keep that path for every
// device, then add each connected scene's homeScreenController and de-duplicate.
int cyl_find_homes(CylHome *homes, int cap)
{
    if (!homes || cap <= 0) return 0;
    int count = 0;
    CylHome home;

    uint64_t controller = cyl_main(r_class("SBIconController"), "sharedInstance", 0, 0);
    uint64_t manager = r_responds(controller, "iconManager")
        ? cyl_main(controller, "iconManager", 0, 0) : 0;
    if (cyl_home_from_manager(manager, 0, &home)) homes[count++] = home;

    uint64_t appClass = r_class("UIApplication");
    uint64_t app = r_is_objc_ptr(appClass)
        ? cyl_main(appClass, "sharedApplication", 0, 0) : 0;
    if (r_is_objc_ptr(app) && r_responds(app, "connectedScenes")) {
        uint64_t set = r_msg2_main_retained(app, "connectedScenes");
        uint64_t scenes = r_is_objc_ptr(set) && r_responds(set, "allObjects")
            ? r_msg2_main_retained(set, "allObjects") : 0;
        if (r_is_objc_ptr(scenes)) {
            uint64_t sceneCount = cyl_send(scenes, "count", 0, 0);
            for (uint64_t i = 0; i < sceneCount && i < 16 && count < cap; i++) {
                uint64_t scene = cyl_send(scenes, "objectAtIndex:", i, 0);
                if (!r_is_objc_ptr(scene) || !r_responds(scene, "homeScreenController"))
                    continue;
                uint64_t sceneHome = cyl_main(scene, "homeScreenController", 0, 0);
                if (!cyl_home_from_controller(sceneHome, scene, &home)) continue;
                bool seen = false;
                for (int j = 0; j < count; j++) {
                    if (homes[j].folderView == home.folderView ||
                        homes[j].scrollView == home.scrollView) {
                        seen = true;
                        break;
                    }
                }
                if (!seen) homes[count++] = home;
            }
            r_release(scenes);
        }
        if (r_is_objc_ptr(set)) r_release(set);
    }
    return count;
}

// SpringBoard archives what is asked for, so nothing has to be read one by one.
static id cyl_read_archived(uint64_t object, NSSet<Class> *classes)
{
    uint64_t data = cyl_main(r_class("NSKeyedArchiver"), "archivedDataWithRootObject:", object, 0);
    if (!r_is_objc_ptr(data)) return nil;
    cyl_send(data, "retain", 0, 0);
    uint64_t length = cyl_send(data, "length", 0, 0), bytes = cyl_send(data, "bytes", 0, 0);
    NSMutableData *local = nil;
    if (bytes && length && length < (4u << 20)) {
        local = [NSMutableData dataWithLength:length];
        if (!remote_read(bytes, local.mutableBytes, length)) local = nil;
    }
    r_release(data);
    return local ? [NSKeyedUnarchiver unarchivedObjectOfClasses:classes fromData:local error:nil] : nil;
}

// A whole number that a page reports about its grid; 0 if it doesn't say.
static long cyl_grid_value(uint64_t list, const char *sel)
{
    if (!r_responds(list, sel)) return 0;
    uint64_t value = cyl_main(list, sel, 0, 0);
    return r_last_main_ok() && value > 0 && value <= 1024 ? (long)value : 0;
}

// Where SpringBoard puts the first cell of a page's grid, and the next ones. The
// two numbers of a coordinate have changed places between iOS versions, so this
// looks at which way each one goes. A widget can cover the cells asked for on one
// page, so others are tried. `places` gets the origins of all cells: asked for one by
// one, since each is rounded to pixels for itself.
static void cyl_read_grid(uint64_t lists, NSUInteger count, CylGeometry *g, NSArray<NSArray<NSValue *> *> *pages,
                          NSMutableArray<NSValue *> *places)
{
    static const uint64_t cells[3][2] = { { 1, 1 }, { 2, 1 }, { 1, 2 } };
    for (NSUInteger p = 0; p < count && p < 4; p++) {
        uint64_t list = cyl_main(lists, "objectAtIndex:", p, 0);
        if (!r_responds(list, "originForIconAtCoordinate:")) return;
        CGPoint at[3] = {{0}};
        for (int i = 0; i < 3; i++)
            if (!r_msg2_main_struct_ret(list, "originForIconAtCoordinate:", &at[i], sizeof(at[i]),
                                        cells[i], sizeof(cells[i]), NULL, 0, NULL, 0, NULL, 0)) return;
        const bool columnFirst = fabs(at[1].x - at[0].x) > fabs(at[1].y - at[0].y);
        const CGPoint column = at[columnFirst ? 1 : 2], row = at[columnFirst ? 2 : 1];
        const CGSize pitch = CGSizeMake(column.x - at[0].x, row.y - at[0].y);
        if (!(fabs(pitch.width) > 20 && fabs(pitch.width) < 1000 && pitch.height > 20 && pitch.height < 1000)) continue;
        // The icons that are there have to agree.
        for (NSArray<NSValue *> *icons in pages)
            for (NSValue *icon in icons) {
                const double x = (icon.CGRectValue.origin.x - at[0].x) / pitch.width, y = (icon.CGRectValue.origin.y - at[0].y) / pitch.height;
                if (fabs(x - round(x)) > 0.25 || fabs(y - round(y)) > 0.25) return;
            }
        g->firstCell = at[0];
        g->cellPitch = pitch;
        if (!places || g->columns * g->rows > CYL_MAX_CELLS) return;
        for (long i = 0; i < g->columns * g->rows; i++) {
            const uint64_t c = i % g->columns + 1, r = i / g->columns + 1;
            const uint64_t cell[2] = { columnFirst ? c : r, columnFirst ? r : c };
            CGPoint origin = CGPointZero;
            if (!r_msg2_main_struct_ret(list, "originForIconAtCoordinate:", &origin, sizeof(origin),
                                        cell, sizeof(cell), NULL, 0, NULL, 0, NULL, 0)) return;
            // Only what lies on the grid.
            if (fabs(origin.x - at[0].x - (c - 1.0) * pitch.width) < 0.25 * fabs(pitch.width) &&
                fabs(origin.y - at[0].y - (r - 1.0) * pitch.height) < 0.25 * pitch.height)
                [places addObject:[NSValue valueWithCGPoint:origin]];
        }
        return;
    }
}

double cyl_screen_width(const CylHome *home)
{
    CGRect scroll = CGRectZero;
    if (!r_msg2_main_struct_ret(home->layer, "bounds", &scroll, sizeof(scroll),
                                NULL, 0, NULL, 0, NULL, 0, NULL, 0)) return 0;
    return scroll.size.width;
}

// How far SpringBoard scrolls from one page to the next; 0 if it doesn't say. Where
// the pages are doesn't tell: on the inner screen of an iPhone Duo they are moved
// closer together while both are on the screen, and further apart next to it.
static double cyl_page_step(uint64_t folderView)
{
    if (!r_responds(folderView, "_scrollOffsetForPageAtIndex:")) return 0;
    // Any two pages of icons will do; SpringBoard numbers them from 100.
    CGPoint at[2] = {{0}};
    for (int i = 0; i < 2; i++) {
        const int64_t page = 100 + i;
        if (!r_msg2_main_struct_ret(folderView, "_scrollOffsetForPageAtIndex:", &at[i], sizeof(at[i]),
                                    &page, sizeof(page), NULL, 0, NULL, 0, NULL, 0)) return 0;
    }
    return fabs(at[1].x - at[0].x);
}

// Where the pages are, and the frames of the icons on each, in reading order.
// How much taller an icon's view is than its picture: it has the name below, and as
// much above. The page only tells the picture's place.
static double cyl_name_height(uint64_t list, NSArray<NSValue *> *icons)
{
    const uint64_t first = 0;
    CGRect picture = CGRectZero;
    if (icons.count == 0 || !r_msg2_main_struct_ret(list, "rectForIconAtIndex:", &picture, sizeof(picture),
                                                    &first, sizeof(first), NULL, 0, NULL, 0, NULL, 0)) return 0;
    for (NSValue *icon in icons) {
        const CGRect r = icon.CGRectValue;
        if (fabs(CGRectGetMidX(r) - CGRectGetMidX(picture)) < 1 && fabs(CGRectGetMidY(r) - CGRectGetMidY(picture)) < 1)
            return fmin(fmax(r.size.height - picture.size.height, 0), 60);
    }
    return 0;
}

// Where a page puts its icons, in reading order, also those it has no views for.
static NSArray<NSValue *> *cyl_page_icons(uint64_t list, double name)
{
    const uint64_t count = cyl_send(cyl_main(cyl_main(list, "model", 0, 0), "icons", 0, 0), "count", 0, 0);
    NSMutableArray<NSValue *> *icons = [NSMutableArray array];
    for (uint64_t i = 0; i < count && i < 256; i++) {
        CGRect icon = CGRectZero;
        if (!r_msg2_main_struct_ret(list, "rectForIconAtIndex:", &icon, sizeof(icon), &i, sizeof(i), NULL, 0, NULL, 0, NULL, 0)) return nil;
        if (icon.size.width > 1 && isfinite(icon.origin.x) && isfinite(icon.origin.y))
            [icons addObject:[NSValue valueWithCGRect:CGRectInset(icon, 0, -name / 2)]];
    }
    return cyl_reading_order(icons);
}

// The grid of the pages in the remote array `lists`, whose icons are in `pages`.
static void cyl_read_geometry(CylLayout *layout, uint64_t lists, NSUInteger count,
                              NSDictionary<NSNumber *, NSArray<NSValue *> *> *pages, double height, double screenHeight,
                              NSMutableArray<NSValue *> *cells)
{
    NSMutableSet<NSNumber *> *columns = [NSMutableSet set], *rows = [NSMutableSet set];
    for (NSArray<NSValue *> *icons in pages.allValues)
        for (NSValue *icon in icons) {
            [columns addObject:@(lround(CGRectGetMidX(icon.CGRectValue) / 8))];
            [rows addObject:@(lround(CGRectGetMidY(icon.CGRectValue) / 8))];
        }
    // Side by side, a page's step is what the scripts take for the screen, so that
    // what they move by the width of it goes as far as a page turn.
    const double width = layout->visible > 1 ? layout->step : layout->screenWidth;
    uint64_t first = cyl_main(lists, "firstObject", 0, 0);
    CylGeometry *g = &layout->geometry;
    g->page = CGSizeMake(width, height);
    g->screen = CGSizeMake(width, fmax(screenHeight, height));
    g->columns = cyl_grid_value(first, "iconColumnsForCurrentOrientation") ?: MAX(1, (long)columns.count);
    g->rows = cyl_grid_value(first, "iconRowsForCurrentOrientation") ?: MAX(1, (long)rows.count);
    g->maxIcons = cyl_grid_value(first, "maximumIconCount") ?: g->columns * g->rows;
    cyl_read_grid(lists, count, g, pages.allValues, cells);
}

bool cyl_read_layout(const CylHome *home, int slot, CylLayout *layout, NSMutableDictionary<NSNumber *, NSArray<NSValue *> *> *pages,
                     NSMutableArray<NSValue *> *cells)
{
    memset(layout, 0, sizeof(*layout));
    layout->slot = slot;
    CGRect scroll = CGRectZero;
    if (!r_msg2_main_struct_ret(home->layer, "bounds", &scroll, sizeof(scroll),
                                NULL, 0, NULL, 0, NULL, 0, NULL, 0) || scroll.size.width < 100) return false;
    static const char *const paths[] = {
        "iconListViews.layer.position", "iconListViews.layer.bounds", "iconListViews.layer.sublayers.position",
        "iconListViews.layer.sublayers.bounds", "iconListViews.layer.sublayers.delegate.class.description",
    };
    NSArray *read[5] = {0};
    NSSet<Class> *classes = [NSSet setWithObjects:NSArray.class, NSValue.class, NSString.class, NSNull.class, nil];
    for (int i = 0; i < 5; i++) {
        uint64_t path = r_nsstr_retained(paths[i]);
        uint64_t value = r_is_objc_ptr(path) ? cyl_main(home->folderView, "valueForKeyPath:", path, 0) : 0;
        if (r_is_objc_ptr(path)) r_release(path);
        if (r_is_objc_ptr(value)) read[i] = cyl_read_archived(value, classes);
        if (![read[i] isKindOfClass:NSArray.class] || read[i].count == 0 || read[i].count != read[0].count) {
            printf("[CYLINDER] could not read %s\n", paths[i]);
            return false;
        }
    }

    NSMutableArray<NSNumber *> *middles = [NSMutableArray array];
    double pageWidth = 0;
    for (NSUInteger p = 0; p < read[0].count; p++) {
        [middles addObject:@([read[0][p] CGPointValue].x)];
        pageWidth = fmax(pageWidth, [read[1][p] CGRectValue].size.width);
    }
    layout->screenWidth = scroll.size.width;
    const double turn = cyl_page_step(home->folderView);
    if (turn > 50) [middles setArray:@[@0, @(turn)]];
    if (!cyl_read_steps(layout, middles, pageWidth, scroll.origin.x)) {
        printf("[CYLINDER] pages %.1f apart don't fit a screen of %.1f, scrolled to %.1f\n", layout->step, scroll.size.width, scroll.origin.x);
        return false;
    }
    const double step = layout->step;
    layout->inset = layout->visible > 1 ? (step - pageWidth) / 2 : 0;
    layout->pageWidth = pageWidth;
    for (NSValue *middle in read[0]) {
        const double x = middle.CGPointValue.x - scroll.origin.x;
        const long place = (long)floor(x / step);
        if (place >= 0 && place < layout->visible && place < 4) layout->middle[place] = x;
    }
    layout->firstPage = LONG_MAX;
    layout->lastPage = LONG_MIN;
    double height = 0;
    for (NSUInteger p = 0; p < read[0].count; p++) {
        const long page = (long)floor([read[0][p] CGPointValue].x / step);
        layout->firstPage = MIN(layout->firstPage, page);
        layout->lastPage = MAX(layout->lastPage, page);
        height = fmax(height, [read[1][p] CGRectValue].size.height);
        NSArray *centers = read[2][p], *bounds = read[3][p], *names = read[4][p];
        NSMutableArray<NSValue *> *icons = [NSMutableArray array];
        for (NSArray *list in @[centers, bounds, names]) if (![list isKindOfClass:NSArray.class]) names = nil;
        for (NSUInteger i = 0; i < names.count && i < centers.count && i < bounds.count; i++) {
            if (![names[i] isKindOfClass:NSString.class] || ![names[i] containsString:@"IconView"]) continue;
            const CGPoint c = [centers[i] CGPointValue];
            const CGSize size = [bounds[i] CGRectValue].size;
            [icons addObject:[NSValue valueWithCGRect:CGRectMake(c.x - size.width / 2, c.y - size.height / 2, size.width, size.height)]];
        }
        pages[@(page)] = cyl_reading_order(icons);
    }

    uint64_t lists = cyl_main(home->folderView, "iconListViews", 0, 0);
    // SpringBoard may not have built the icons of the pages that aren't on the screen.
    uint64_t some = cyl_send(lists, "firstObject", 0, 0);
    if (r_responds(some, "rectForIconAtIndex:") && r_responds(some, "model")) {
        double name = 0;
        for (NSUInteger p = 0; p < read[0].count && !name; p++)
            name = cyl_name_height(cyl_send(lists, "objectAtIndex:", p, 0), pages[@((long)floor([read[0][p] CGPointValue].x / step))]);
        for (NSUInteger p = 0; p < read[0].count; p++) {
            uint64_t list = cyl_send(lists, "objectAtIndex:", p, 0);
            NSNumber *page = @((long)floor([read[0][p] CGPointValue].x / step));
            if (cyl_send(cyl_main(cyl_main(list, "model", 0, 0), "icons", 0, 0), "count", 0, 0) <= pages[page].count) continue;
            NSArray<NSValue *> *icons = cyl_page_icons(list, name);
            if (icons.count > pages[page].count) pages[page] = icons;
        }
    }
    cyl_read_geometry(layout, lists, read[0].count, pages, height,
                      home->screenHeight > 0 ? home->screenHeight : UIScreen.mainScreen.bounds.size.height, cells);
    return layout->lastPage - layout->firstPage < 64;
}

#pragma mark - Building in SpringBoard


uint64_t cyl_keep(CylBuild *b, uint64_t obj)
{
    if (b->failed || !r_is_objc_ptr(obj)) { b->failed = true; return 0; }
    cyl_send(b->keep, "addObject:", obj, 0);
    if (!r_last_call_ok()) b->failed = true;
    return obj;
}

bool cyl_set_in_slot(uint64_t layer, const char *key, int slot, uint64_t value)
{
    return cyl_set(layer, cyl_in_slot(@(key), slot).UTF8String, value);
}

uint64_t cyl_string(CylBuild *b, const char *text)
{
    uint64_t s = r_nsstr_retained(cyl_in_slot(@(text), b->slot).UTF8String);
    cyl_keep(b, s);
    if (r_is_objc_ptr(s)) r_release(s);   // `keep` has it
    return s;
}

uint64_t cyl_cell(const CylBuild *b, int cell) { return b->cells + 8 * (uint64_t)cell; }

void cyl_argument(CylBuild *b, uint64_t inv, int index, uint64_t value)
{
    if (b->failed) return;
    uint64_t scratch = cyl_cell(b, C_COUNT);
    if (!remote_write64(scratch, value)) { b->failed = true; return; }
    cyl_send(inv, "setArgument:atIndex:", scratch, (uint64_t)index);
    if (!r_last_call_ok()) b->failed = true;
}

// [target sel:a0 ...:a1]. `types` is the method's type encoding. A 0 target is
// filled in from a cell when it runs.
uint64_t cyl_inv(CylBuild *b, uint64_t target, const char *sel, const char *types, uint64_t a0, uint64_t a1)
{
    if (b->failed) return 0;
    uint64_t ctypes = r_alloc_str(types);
    uint64_t sig = ctypes ? cyl_send(r_class("NSMethodSignature"), "signatureWithObjCTypes:", ctypes, 0) : 0;
    uint64_t inv = r_is_objc_ptr(sig) ? cyl_send(r_class("NSInvocation"), "invocationWithMethodSignature:", sig, 0) : 0;
    if (ctypes) r_free(ctypes);
    if (!cyl_keep(b, inv)) return 0;
    cyl_argument(b, inv, 1, r_sel(sel));
    if (target) cyl_argument(b, inv, 0, target);
    size_t arguments = 0;
    for (const char *c = strchr(types, ':') + 1; *c; c++) arguments += *c != '^';
    if (arguments > 0 && a0) cyl_argument(b, inv, 2, a0);
    if (arguments > 1 && a1) cyl_argument(b, inv, 3, a1);
    return inv;
}

uint64_t cyl_list(CylBuild *b)
{
    return cyl_keep(b, cyl_send(r_class("NSMutableArray"), "array", 0, 0));
}

void cyl_add(CylBuild *b, uint64_t list, uint64_t inv)
{
    if (b->failed || !list || !inv) { b->failed = true; return; }
    cyl_send(list, "addObject:", inv, 0);
    if (!r_last_call_ok()) b->failed = true;
}

// Adds `inv` and then a step that copies its result into a cell.
void cyl_add_result(CylBuild *b, uint64_t list, uint64_t inv, int cell)
{
    cyl_add(b, list, inv);
    cyl_add(b, list, cyl_inv(b, inv, "getReturnValue:", "v@:^v", cyl_cell(b, cell), 0));
}

// Adds a step that sets argument `index` of `inv` from a cell (0 = target).
void cyl_add_load(CylBuild *b, uint64_t list, uint64_t inv, int index, int cell)
{
    cyl_add(b, list, cyl_inv(b, inv, "setArgument:atIndex:", "v@:^vq", cyl_cell(b, cell), (uint64_t)index));
}

// One invocation that runs a whole list. A 0 list comes from a cell.
uint64_t cyl_run(CylBuild *b, uint64_t list)
{
    return cyl_inv(b, list, "makeObjectsPerformSelector:", "v@::", b->invoke, 0);
}

uint64_t cyl_eval(CylBuild *b, NSString *format, uint64_t object)
{
    if (b->failed) return 0;
    uint64_t text = cyl_string(b, format.UTF8String);
    uint64_t expr = cyl_keep(b, cyl_send(r_class("NSExpression"), "expressionWithFormat:argumentArray:", text, b->none));
    return cyl_inv(b, expr, "expressionValueWithObject:context:", "@@:@@", object, 0);
}

// Runs the list the scroll layer keeps under `key`, if `condition` holds there.
void cyl_add_if(CylBuild *b, uint64_t list, uint64_t layer, NSString *condition, const char *key)
{
    cyl_add_result(b, list, cyl_eval(b, [NSString stringWithFormat:@"TERNARY(%@, %s, %.*sNone)", condition, key,
                                         strncmp(key, "fold", 4) ? 3 : 4, key], layer), C_RUN);
    uint64_t run = cyl_run(b, 0);
    cyl_add_load(b, list, run, 0, C_RUN);
    cyl_add(b, list, run);
}

// Smooths the edges of icons that weren't looked at yet: Core Animation draws a
// tilted layer's edges as steps unless the layer allows better, and an icon's
// picture is some layers down. Marks what it changes, for cyl_roughen.
void cyl_add_smooth(CylBuild *b, uint64_t list, uint64_t layer, const char *pages, const char *mark)
{
    uint64_t key = cyl_string(b, mark), one = cyl_keep(b, cyl_number(1)), two = cyl_keep(b, cyl_number(2));
    uint64_t allows = cyl_string(b, "allowsEdgeAntialiasing");
    cyl_add_result(b, list, cyl_eval(b, [NSString stringWithFormat:
        @"SUBQUERY(SUBQUERY(%s, $p, $p.sublayers != nil).@unionOfArrays.sublayers, $l, $l.%s == nil)", pages, mark], layer), C_LEVEL);
    uint64_t seen = cyl_inv(b, 0, "setValue:forKey:", "v@:@@", one, key);
    cyl_add_load(b, list, seen, 0, C_LEVEL);
    cyl_add(b, list, seen);
    for (int depth = 0; depth < CYL_SMOOTH_DEPTH && !b->failed; depth++) {
        uint64_t rough = cyl_eval(b, @"SUBQUERY(SELF, $l, $l.allowsEdgeAntialiasing == 0)", 0);
        cyl_add_load(b, list, rough, 2, C_LEVEL);
        cyl_add_result(b, list, rough, C_ROUGH);
        const uint64_t set[2] = { cyl_inv(b, 0, "setValue:forKey:", "v@:@@", one, allows),
                                  cyl_inv(b, 0, "setValue:forKey:", "v@:@@", two, key) };
        for (int i = 0; i < 2; i++) { cyl_add_load(b, list, set[i], 0, C_ROUGH); cyl_add(b, list, set[i]); }
        if (depth == CYL_SMOOTH_DEPTH - 1) break;
        uint64_t deeper = cyl_eval(b, @"SUBQUERY(SELF, $l, $l.sublayers != nil).@unionOfArrays.sublayers", 0);
        cyl_add_load(b, list, deeper, 2, C_LEVEL);
        cyl_add_result(b, list, deeper, C_LEVEL);
    }
}

// The baked table, read by SpringBoard from one archive.
uint64_t cyl_send_table(CylBuild *b, NSDictionary *table)
{
    NSData *plain = [NSKeyedArchiver archivedDataWithRootObject:table requiringSecureCoding:NO error:nil];
    NSData *packed = [plain compressedDataUsingAlgorithm:NSDataCompressionAlgorithmZlib error:nil];
    uint64_t data = packed.length ? cyl_keep(b, cyl_send(r_class("NSMutableData"), "data", 0, 0)) : 0;
    uint64_t buffer = data ? cyl_calloc(CYL_CHUNK) : 0;
    bool ok = buffer != 0;
    for (NSUInteger at = 0; ok && at < packed.length; at += CYL_CHUNK) {
        NSUInteger n = MIN((NSUInteger)CYL_CHUNK, packed.length - at);
        ok = remote_write(buffer, (const uint8_t *)packed.bytes + at, n);
        if (ok) { cyl_send(data, "appendBytes:length:", buffer, n); ok = r_last_call_ok(); }
    }
    if (buffer) r_free(buffer);
    if (!ok) { b->failed = true; return 0; }
    uint64_t raw = cyl_send(data, "decompressedDataUsingAlgorithm:error:", NSDataCompressionAlgorithmZlib, 0);
    if (!r_is_objc_ptr(raw) || cyl_send(raw, "length", 0, 0) != plain.length) { b->failed = true; return 0; }
    uint64_t remote = cyl_keep(b, cyl_send(r_class("NSKeyedUnarchiver"), "unarchiveObjectWithData:", raw, 0));
    if (!remote || cyl_send(remote, "count", 0, 0) != table.count) { b->failed = true; return 0; }
    printf("[CYLINDER] sent %lu animation(s), %lu KB (%lu KB unpacked)\n", (unsigned long)table.count,
           (unsigned long)packed.length / 1024, (unsigned long)plain.length / 1024);
    return remote;
}

#pragma mark - Install / remove

uint64_t cyl_filtered(uint64_t array, const char *condition)
{
    uint64_t format = r_nsstr_retained(condition);
    uint64_t predicate = r_is_objc_ptr(format) ? cyl_send(r_class("NSPredicate"), "predicateWithFormat:argumentArray:", format, 0) : 0;
    uint64_t found = r_is_objc_ptr(predicate) ? cyl_main(array, "filteredArrayUsingPredicate:", predicate, 0) : 0;
    if (r_is_objc_ptr(format)) r_release(format);
    return found;
}

// Undoes cyl_add_smooth. An icon that has left its page since keeps its smooth
// edges, which don't show.
void cyl_roughen(uint64_t icons, const char *mark)
{
    uint64_t path = r_nsstr_retained("@unionOfArrays.sublayers"), zero = cyl_number(0);
    for (int depth = 0; depth < CYL_SMOOTH_DEPTH && r_is_objc_ptr(icons) && r_is_objc_ptr(path); depth++) {
        uint64_t changed = cyl_filtered(icons, [NSString stringWithFormat:@"%s == 2", mark].UTF8String);
        if (r_is_objc_ptr(changed)) cyl_set(changed, "allowsEdgeAntialiasing", zero);
        cyl_set(icons, mark, 0);
        uint64_t parents = cyl_filtered(icons, "sublayers != nil");
        icons = r_is_objc_ptr(parents) ? cyl_main(parents, "valueForKeyPath:", path, 0) : 0;
    }
    if (r_is_objc_ptr(path)) r_release(path);
}

static uint64_t cyl_state(const CylHome *home, int slot)
{
    return cyl_get(home->layer, cyl_in_slot(@CYL_STATE, slot).UTF8String);
}

static bool cyl_remove_slot(const CylHome *home, int slot)
{
    uint64_t state = cyl_state(home, slot);
    if (!state) return true;
    uint64_t item[S_COUNT];
    // One that Cyanide 2.0.10 installed has fewer things in it.
    const uint64_t items = cyl_send(state, "count", 0, 0);
    if (!r_last_call_ok() || items <= S_HANDLING) return false;
    for (int i = 0; i < S_COUNT; i++) item[i] = (uint64_t)i < items ? cyl_send(state, "objectAtIndex:", (uint64_t)i, 0) : 0;

    // First stop everything that could still run.
    uint64_t center = cyl_send(r_class("NSNotificationCenter"), "defaultCenter", 0, 0);
    bool ok = true;
    static const int listening[] = { S_WAKE, S_START, S_SETTLE, S_LIT, S_DARK };
    for (size_t i = 0; i < sizeof(listening) / sizeof(listening[0]); i++) {
        if (!item[listening[i]]) continue;
        cyl_main(center, "removeObserver:", item[listening[i]], 0);
        ok = ok && r_last_main_ok();
    }
    cyl_main(item[S_LINK], "setEnabled:", 0, 0);
    ok = ok && r_last_main_ok();
    // Waiting for the end of a swipe first: it would order the tidying.
    const uint64_t waiting[] = { item[S_FINISH], item[S_TIDY], item[S_AWAKE] };
    for (int i = 0; i < 3; i++) {
        if (!waiting[i]) continue;
        cyl_main(r_class("NSObject"), "cancelPreviousPerformRequestsWithTarget:", waiting[i], 0);
        ok = ok && r_last_main_ok();
    }
    if (!ok) return false;

    uint64_t name = r_nsstr_retained(CYL_ANIM);
    uint64_t remove = r_sel("removeAnimationForKey:");
    uint64_t rest = cyl_number(CYL_REST_TIME), one = cyl_number(1);
    uint64_t pages = cyl_get(home->layer, cyl_in_slot(@"cylPages", slot).UTF8String);
    if (pages) {
        ok = cyl_set(pages, "timeOffset", rest) && cyl_set(pages, "speed", one);
        cyl_main(pages, "makeObjectsPerformSelector:withObject:", remove, name);
        cyl_set(pages, CYL_KEY, 0);
        uint64_t path = r_nsstr_retained("@unionOfArrays.sublayers");
        uint64_t icons = cyl_main(pages, "valueForKeyPath:", path, 0);
        if (r_is_objc_ptr(icons)) {
            cyl_main(icons, "makeObjectsPerformSelector:withObject:", remove, name);
            cyl_set(icons, CYL_KEY, 0);
            if (item[S_TIDY]) cyl_roughen(icons, CYL_SMOOTH);
        }
        if (r_is_objc_ptr(path)) r_release(path);
    }
    if (r_is_objc_ptr(name)) r_release(name);
    cyl_main(home->folderView, "setIconVisibilityHandling:", cyl_send(item[S_HANDLING], "integerValue", 0, 0), 0);

    static const char *const keys[] = { "cylTable", "cylPages", "cylTodo", "cylLoop", "cylStart", "cylStop", "cylTidy", "cylWake", "cylWakeOnce", "cylNone", "cylOn", CYL_STATE };
    for (size_t i = 0; i < sizeof(keys) / sizeof(keys[0]); i++) ok = cyl_set_in_slot(home->layer, keys[i], slot, 0) && ok;
    return ok;
}

static bool cyl_remove(const CylHome *home)
{
    bool ok = true;
    for (int slot = 0; slot < CYL_SLOTS; slot++) ok = cyl_remove_slot(home, slot) && ok;
    return ok;
}

// Runs `inv` after `delay`, in the run loop's default mode: never while a finger
// is down or a page still moves after a swipe.
uint64_t cyl_later(CylBuild *b, uint64_t inv, double delay)
{
    uint64_t later = cyl_inv(b, inv, "performSelector:withObject:afterDelay:", "v@::@d", b->invoke, 0);
    uint64_t bits;
    memcpy(&bits, &delay, sizeof(bits));
    cyl_argument(b, later, 4, bits);
    return later;
}

uint64_t cyl_not_yet(CylBuild *b, uint64_t inv)
{
    return cyl_inv(b, r_class("NSObject"), "cancelPreviousPerformRequestsWithTarget:", "v@:@", inv, 0);
}

// Runs `inv` unless icons are being edited: pages turn plainly then, also those
// an icon is dragged to, and icons that move get their effect with the next swipe.
static uint64_t cyl_unless_editing(CylBuild *b, const CylHome *home, uint64_t inv, const char *key)
{
    if (b->failed || !r_responds(home->folderView, "isEditing")) return inv;
    uint64_t only = cyl_list(b), list = cyl_list(b);
    cyl_add(b, only, inv);
    if (b->failed || !cyl_set_in_slot(home->layer, key, b->slot, only)) { b->failed = true; return 0; }
    cyl_add_result(b, list, cyl_eval(b, [NSString stringWithFormat:
        @"TERNARY(editing == 1, scrollView.layer.cylNone, scrollView.layer.%s)", key], home->folderView), C_RUN);
    uint64_t run = cyl_run(b, 0);
    cyl_add_load(b, list, run, 0, C_RUN);
    cyl_add(b, list, run);
    return cyl_run(b, list);
}

// The invocation lists. Fills wake, start, settle and first, bind, tidy and finish.
static void cyl_build_lists(CylBuild *b, const CylHome *home, uint64_t table, uint64_t link, uint64_t tick,
                            uint64_t tickSet, const CylLayout *layout, bool perIcon, bool tilts, uint64_t handling,
                            uint64_t out[4], uint64_t *bind, uint64_t *tidy, uint64_t *finish, uint64_t shown[3])
{
    const uint64_t layer = home->layer;
    const double width = layout->step, screen = layout->screenWidth;
    uint64_t valueForKeyPath = 0;
    uint64_t offsetKey = cyl_string(b, "timeOffset"), speedKey = cyl_string(b, "speed");
    uint64_t boundKey = cyl_string(b, CYL_KEY), animName = cyl_string(b, CYL_ANIM);
    uint64_t todoKey = cyl_string(b, "cylTodo");

    // --- loop: bind the next layer that needs it; nothing once they run out ---
    uint64_t step = cyl_list(b);
    uint64_t next = cyl_inv(b, 0, "nextObject", "@@:", 0, 0);
    cyl_add_result(b, step, next, C_LAYER);
    uint64_t key = cyl_eval(b, [NSString stringWithFormat:@"TERNARY(SELF != nil, %@, nil)",
                                cyl_key_format(@"", width, perIcon, layout->slot)], 0);
    cyl_add_load(b, step, key, 2, C_LAYER);
    cyl_add_result(b, step, key, C_KEY);
    uint64_t lookup = cyl_inv(b, table, "objectForKey:", "@@:@", 0, 0);
    cyl_add_load(b, step, lookup, 2, C_KEY);
    cyl_add_result(b, step, lookup, C_ANIM);
    uint64_t add = cyl_inv(b, 0, "addAnimation:forKey:", "v@:@@", 0, animName);
    cyl_add_load(b, step, add, 0, C_LAYER);
    cyl_add_load(b, step, add, 2, C_ANIM);
    cyl_add(b, step, add);
    uint64_t mark = cyl_inv(b, 0, "setValue:forKey:", "v@:@@", 0, boundKey);
    cyl_add_load(b, step, mark, 0, C_LAYER);
    cyl_add_load(b, step, mark, 2, C_KEY);
    cyl_add(b, step, mark);
    uint64_t many = step;
    for (int i = 0; i < CYL_LOOP_DOUBLINGS && !b->failed; i++)
        many = cyl_keep(b, cyl_send(many, "arrayByAddingObjectsFromArray:", many, 0));
    uint64_t loop = cyl_list(b);
    uint64_t enumerate = cyl_inv(b, 0, "objectEnumerator", "@@:", 0, 0);
    cyl_add_load(b, loop, enumerate, 0, C_TODO);
    cyl_add_result(b, loop, enumerate, C_ENUM);
    cyl_add_load(b, loop, next, 0, C_ENUM);
    cyl_add(b, loop, cyl_run(b, many));

    // --- bind: which layers are new or have moved; usually none ---
    // The first list looks at every page, the second only at those a swipe can
    // reach from here: this one and its neighbours.
    uint64_t binds[2];
    NSString *k = cyl_key_format(@"$l.", width, perIcon, layout->slot);
    NSString *near = [NSString stringWithFormat:
        @" AND $p.position.x > bounds.origin.x - %.6f AND $p.position.x < bounds.origin.x + %.6f", 1.1 * width, (layout->visible + 1.1) * width];
    uint64_t keepTodo = cyl_inv(b, layer, "setValue:forKey:", "v@:@@", 0, todoKey);
    for (int i = 0; i < 2; i++) {
        uint64_t bindList = cyl_list(b);
        NSString *all = !perIcon ? @"cylPages" : [NSString stringWithFormat:
            @"SUBQUERY(cylPages, $p, $p.sublayers != nil%@).@unionOfArrays.sublayers", i ? near : @""];
        uint64_t find = cyl_eval(b, [NSString stringWithFormat:
            @"SUBQUERY(%@, $l, ($l.%s != %@ OR FUNCTION($l, 'animationForKey:', '%s') == nil) AND FUNCTION(cylTable, 'objectForKey:', %@) != nil)",
            all, CYL_KEY, k, CYL_ANIM, k], layer);
        cyl_add_result(b, bindList, find, C_TODO);
        cyl_add_load(b, bindList, keepTodo, 2, C_TODO);
        cyl_add(b, bindList, keepTodo);
        // Not @count: inside an expression it doesn't evaluate on an array.
        cyl_add_if(b, bindList, layer, @"cylTodo != cylNone", "cylLoop");
        binds[i] = cyl_run(b, bindList);
    }
    *bind = binds[0];

    // --- tidy ---
    uint64_t tidyList = cyl_list(b);
    cyl_add(b, tidyList, binds[0]);
    if (tilts) cyl_add_smooth(b, tidyList, layer, "cylPages", CYL_SMOOTH);
    *tidy = cyl_run(b, tidyList);
    uint64_t later = cyl_later(b, *tidy, CYL_TIDY_DELAY), notYet = cyl_not_yet(b, *tidy);

    // --- start ---
    uint64_t start = cyl_list(b);
    // SpringBoard owns this setting and may put it back; asking again is free.
    cyl_add(b, start, cyl_inv(b, home->folderView, "setIconVisibilityHandling:", "v@:q", CYL_ALL_PAGES_VISIBLE, 0));
    valueForKeyPath = cyl_inv(b, home->folderView, "valueForKeyPath:", "@@:@", cyl_string(b, "iconListViews.layer"), 0);
    cyl_add_result(b, start, valueForKeyPath, C_PAGES);
    uint64_t keepPages = cyl_inv(b, layer, "setValue:forKey:", "v@:@@", 0, cyl_string(b, "cylPages"));
    cyl_add_load(b, start, keepPages, 2, C_PAGES);
    cyl_add(b, start, keepPages);
    // The layer keeps its old array when the new one is equal, so go on with
    // the one it has; the other is freed after this event.
    cyl_add_result(b, start, cyl_inv(b, layer, "valueForKey:", "@@:@", cyl_string(b, "cylPages"), 0), C_PAGES);
    uint64_t freeze = cyl_inv(b, 0, "setValue:forKey:", "v@:@@", cyl_keep(b, cyl_number(0)), speedKey);
    uint64_t past = cyl_inv(b, 0, "setValue:forKey:", "v@:@@", cyl_keep(b, cyl_number(CYL_REST_TIME)), offsetKey);
    uint64_t go = cyl_inv(b, 0, "setValue:forKey:", "v@:@@", cyl_keep(b, cyl_number(1)), speedKey);
    cyl_add_load(b, start, tickSet, 0, C_PAGES);
    cyl_add_load(b, start, freeze, 0, C_PAGES);
    cyl_add_load(b, start, past, 0, C_PAGES);
    cyl_add_load(b, start, go, 0, C_PAGES);
    cyl_add(b, start, notYet);
    cyl_add(b, start, binds[1]);
    cyl_add(b, start, tick);
    cyl_add(b, start, freeze);
    cyl_add(b, start, cyl_inv(b, link, "setEnabled:", "v@:B", 1, 0));
    uint64_t onKey = cyl_string(b, "cylOn");
    cyl_add(b, start, cyl_inv(b, layer, "setValue:forKey:", "v@:@@", cyl_keep(b, cyl_number(1)), onKey));

    // --- stop ---
    uint64_t stop = cyl_list(b);
    cyl_add(b, stop, past);
    cyl_add(b, stop, go);
    cyl_add(b, stop, cyl_inv(b, link, "setEnabled:", "v@:B", 0, 0));
    cyl_add(b, stop, cyl_inv(b, layer, "setValue:forKey:", "v@:@@", cyl_keep(b, cyl_number(0)), onKey));
    cyl_add(b, stop, later);

    // --- what the notifications run ---
    // Baked for this width; another one (a rotated screen) gets no effect, and one
    // that was on when the screen turned ends.
    NSString *fits = [NSString stringWithFormat:@"bounds.#size.width > %.6f AND bounds.#size.width < %.6f", screen - 0.5, screen + 0.5];
    // Some notifications are for both home screens. The one that is off stays as it is.
    if (home->scene) fits = [fits stringByAppendingFormat:@" AND delegate.window.windowScene.activationState != %d", (int)UISceneActivationStateBackground];
    // A swipe is announced twice when it starts and up to three times when it
    // ends; only the first of each has work to do.
    uint64_t wake = cyl_list(b), wakeOnce = cyl_list(b), settle = cyl_list(b), over = cyl_list(b);
    cyl_add_if(b, wake, layer, fits, "cylStart");
    // Folding the phone announces a scroll as well; PlsDontCrack has the pages then.
    cyl_add_if(b, wakeOnce, layer, [fits stringByAppendingString:@" AND cylOn != 1 AND foldOn != 1"], "cylStart");
    NSString *onPage = [NSString stringWithFormat:
        @"cylOn == 1 AND (bounds.#size.width < %.6f OR bounds.#size.width > %.6f OR (bounds.origin.x / %.6f - floor:(bounds.origin.x / %.6f)) < 0.001 OR (bounds.origin.x / %.6f - floor:(bounds.origin.x / %.6f)) > 0.999)",
        screen - 0.5, screen + 0.5, width, width, width, width];
    cyl_add_if(b, over, layer, onPage, "cylStop");
    *finish = cyl_run(b, over);
    cyl_add(b, settle, cyl_not_yet(b, *finish));
    cyl_add(b, settle, cyl_later(b, *finish, CYL_SETTLE_DELAY));
    out[3] = cyl_run(b, wake);       // for the first time, also while editing
    out[0] = cyl_unless_editing(b, home, out[3], "cylWake");
    out[1] = cyl_unless_editing(b, home, cyl_run(b, wakeOnce), "cylWakeOnce");   // for notifications of any sender
    out[2] = cyl_run(b, settle);

    // One of two home screens: it has the icons of all pages while its screen is on.
    if (home->scene) {
        uint64_t awake = cyl_list(b), lit = cyl_list(b), dark = cyl_list(b);
        cyl_add(b, awake, cyl_inv(b, home->folderView, "setIconVisibilityHandling:", "v@:q", CYL_ALL_PAGES_VISIBLE, 0));
        cyl_add_if(b, awake, layer, [fits stringByAppendingString:@" AND cylPages != nil AND cylOn != 1"], "cylTidy");
        shown[2] = cyl_run(b, awake);
        cyl_add(b, lit, cyl_not_yet(b, shown[2]));
        cyl_add(b, lit, cyl_later(b, shown[2], CYL_HANDOVER_DELAY));
        cyl_add(b, dark, cyl_not_yet(b, shown[2]));
        cyl_add(b, dark, cyl_inv(b, home->folderView, "setIconVisibilityHandling:", "v@:q", handling, 0));
        shown[0] = cyl_run(b, lit);
        shown[1] = cyl_run(b, dark);
    } else {
        for (int i = 0; i < 3; i++) shown[i] = b->none;
    }

    const struct { const char *key; uint64_t value; } kept[] = {
        { "cylNone", b->none }, { "cylTable", table }, { "cylLoop", loop }, { "cylStart", start }, { "cylStop", stop },
        { "cylTidy", tidyList },
    };
    for (size_t i = 0; i < sizeof(kept) / sizeof(kept[0]) && !b->failed; i++)
        if (!cyl_set_in_slot(layer, kept[i].key, b->slot, kept[i].value)) b->failed = true;
}

bool cyl_invoke(uint64_t inv)
{
    cyl_main(inv, "invoke", 0, 0);
    return r_last_main_ok();
}

static bool cyl_install(const CylHome *home, NSDictionary *table, const CylLayout *layout, bool perIcon, bool tilts, uint64_t handling)
{
    CylBuild build = { .slot = layout->slot }, *b = &build;
    uint64_t linkClass = r_class("UIUpdateLink"), phaseClass = r_class("UIUpdateActionPhase");
    if (!r_is_objc_ptr(linkClass) || !r_responds(linkClass, "updateLinkForView:") ||
        !r_responds(phaseClass, "beforeCATransactionCommit")) return false;
    b->keep = cyl_send(r_class("NSMutableArray"), "new", 0, 0);
    b->cells = cyl_calloc(8 * (C_COUNT + 1));
    b->invoke = r_sel("invoke");
    if (!r_is_objc_ptr(b->keep) || !b->cells || !b->invoke) return false;
    b->none = cyl_keep(b, cyl_send(r_class("NSArray"), "array", 0, 0));
    uint64_t remoteTable = cyl_send_table(b, table);

    // --- tick: timeOffset of the pages = the scroll offset, and a screen ---
    uint64_t tickList = cyl_list(b);
    uint64_t offset = cyl_eval(b, [NSString stringWithFormat:@"bounds.origin.x + %.6f",
                                   cyl_ahead(layout->step, layout->visible)], home->layer);
    uint64_t tickSet = cyl_inv(b, 0, "setValue:forKey:", "v@:@@", 0, cyl_string(b, "timeOffset"));
    cyl_add_result(b, tickList, offset, C_X);
    cyl_add_load(b, tickList, tickSet, 2, C_X);
    cyl_add(b, tickList, tickSet);
    uint64_t tick = cyl_run(b, tickList);

    uint64_t link = b->failed ? 0 : cyl_keep(b, cyl_main(linkClass, "updateLinkForView:", home->scrollView, 0));
    uint64_t phase = cyl_main(phaseClass, "beforeCATransactionCommit", 0, 0);
    if (b->failed || !r_is_objc_ptr(phase)) { r_release(b->keep); return false; }
    cyl_main(link, "setEnabled:", 0, 0);
    r_msg2_main(link, "addActionToPhase:target:selector:", phase, tick, b->invoke, 0);
    if (!r_last_main_ok()) b->failed = true;
    // Only after it has an action, or UIKit raises.
    cyl_main(link, "setRequiresContinuousUpdates:", 1, 0);

    uint64_t runs[4] = {0}, shown[3] = {0}, bind = 0, tidy = 0, finish = 0;
    cyl_build_lists(b, home, remoteTable, link, tick, tickSet, layout, perIcon, tilts, handling, runs, &bind, &tidy, &finish, shown);

    uint64_t state = b->failed ? 0 : cyl_send(r_class("NSMutableArray"), "new", 0, 0);
    if (!r_is_objc_ptr(state)) b->failed = true;
    if (b->failed) {
        log_user("[CYLINDER] SpringBoard didn't accept the animations. Nothing changed.\n");
        static const char *const keys[] = { "cylTable", "cylLoop", "cylStart", "cylStop", "cylTidy", "cylWake", "cylWakeOnce", "cylNone" };
        for (size_t i = 0; i < sizeof(keys) / sizeof(keys[0]); i++) cyl_set_in_slot(home->layer, keys[i], b->slot, 0);
        r_release(b->keep);
        return false;
    }
    const uint64_t items[S_COUNT] = {
        [S_KEEP] = b->keep, [S_WAKE] = runs[0], [S_START] = runs[1], [S_SETTLE] = runs[2],
        [S_LINK] = link, [S_HANDLING] = cyl_number((double)handling), [S_TIDY] = tidy,
        [S_FINISH] = finish, [S_LIT] = shown[0], [S_DARK] = shown[1], [S_AWAKE] = shown[2],
    };
    for (int i = 0; i < S_COUNT; i++) cyl_send(state, "addObject:", items[i], 0);
    bool ok = cyl_send(state, "count", 0, 0) == S_COUNT && cyl_set_in_slot(home->layer, CYL_STATE, b->slot, state);
    r_release(state);     // the scroll layer has it, and it has `keep`
    r_release(b->keep);
    if (!ok) return false;

    // Bind everything now, so the first swipe has nothing to do. Not for the other
    // orientation: an icon has one animation, and gets that when the screen turned.
    // Nor for a screen that is off.
    const bool now = !home->dark && fabs(cyl_screen_width(home) - layout->screenWidth) < 1;
    if (now) ok = cyl_invoke(runs[3]);
    for (int i = 0; now && ok && i < 16; i++) {
        ok = cyl_invoke(bind);
        uint64_t todo = cyl_get(home->layer, cyl_in_slot(@"cylTodo", b->slot).UTF8String);
        if (cyl_send(todo, "count", 0, 0) == 0) break;
    }
    ok = ok && (!now || (cyl_invoke(tidy) && cyl_invoke(finish)));

    const struct { const char *name; uint64_t run, object; } events[] = {
        { "_UIScrollViewWillBeginDraggingNotification",      runs[0], home->scrollView },
        // Page turns nobody dragged. Sent by the folder controller, so for any
        // folder; for another one these change nothing on the home screen.
        { "SBFolderControllerWillBeginScrollingNotification", runs[1], 0 },
        { "SBFolderControllerDidEndScrollingNotification",    runs[2], 0 },
        { "_UIScrollViewDidEndDraggingNotification",          runs[2], home->scrollView },
        { "_UIScrollViewDidEndDeceleratingNotification",      runs[2], home->scrollView },
        { "_UIScrollViewAnimationEndedNotification",          runs[2], home->scrollView },
        { "UISceneDidActivateNotification",                   shown[0], home->scene },
        { "UISceneDidEnterBackgroundNotification",            shown[1], home->scene },
    };
    const size_t eventCount = sizeof(events) / sizeof(events[0]) - (home->scene ? 0 : 2);
    uint64_t center = cyl_send(r_class("NSNotificationCenter"), "defaultCenter", 0, 0);
    for (size_t i = 0; ok && i < eventCount; i++) {
        uint64_t name = r_nsstr_retained(events[i].name);
        r_msg2_main(center, "addObserver:selector:name:object:", events[i].run, b->invoke, name, events[i].object);
        ok = r_last_main_ok();
        if (r_is_objc_ptr(name)) r_release(name);
    }
    if (!ok) cyl_remove_slot(home, b->slot);
    return ok;
}

#pragma mark - The other orientation

// How many pages this home screen shows at once in an orientation, if it is one that
// turns with the phone: the inner one of an iPhone Duo, with two in landscape.
static int cyl_pages_when_turned(const CylHome *home, bool toLandscape)
{
    static const char *const slots = "_maximumNumberOfVisiblePageSlotsForOrientation:";
    if (!r_responds(home->folderView, slots) ||
        cyl_main(home->folderView, slots, UIInterfaceOrientationLandscapeRight, 0) != 2 || !r_last_main_ok()) return 0;
    return toLandscape ? 2 : 1;
}

#define CYL_SPARE_INIT "initWithModel:layoutProvider:iconLocation:orientation:iconViewProvider:"

// A page view with the icons of `list`, as large as it is in `orientation`. It has no
// window and no icon view provider, so nothing on the home screen notices it. The
// real page isn't touched: its widgets would lose what they show.
static uint64_t cyl_spare_page(CylBuild *b, uint64_t list, uint64_t orientation, uint64_t bounds)
{
    uint64_t make = cyl_inv(b, cyl_send(cyl_send(list, "class", 0, 0), "alloc", 0, 0), CYL_SPARE_INIT, "@@:@@@q@",
                            cyl_keep(b, cyl_main(list, "model", 0, 0)), cyl_keep(b, cyl_main(list, "layoutProvider", 0, 0)));
    cyl_argument(b, make, 4, cyl_keep(b, cyl_main(list, "iconLocation", 0, 0)));
    cyl_argument(b, make, 5, orientation);
    uint64_t page = 0;
    if (b->failed || !cyl_invoke(make)) return 0;
    cyl_send(make, "getReturnValue:", b->cells, 0);
    if (!remote_read(b->cells, &page, sizeof(page)) || !r_is_objc_ptr(page)) return 0;
    cyl_keep(b, page);
    r_release(page);
    cyl_main(page, "setValue:forKey:", bounds, cyl_string(b, "bounds"));
    static const char *const same[][2] = {
        { "layoutInsetsMode", "setLayoutInsetsMode:" }, { "additionalLayoutInsets", "setAdditionalLayoutInsets:" },
        { "automaticallyAdjustsLayoutMetricsToFit", "setAutomaticallyAdjustsLayoutMetricsToFit:" },
        { "automaticallyReversedLayoutOrientations", "setAutomaticallyReversedLayoutOrientations:" },
    };
    for (size_t i = 0; i < sizeof(same) / sizeof(same[0]); i++) {
        if (!r_responds(list, same[i][0]) || !r_responds(list, same[i][1])) continue;
        uint64_t key = cyl_string(b, same[i][0]), value = cyl_main(list, "valueForKey:", key, 0);
        if (value) cyl_main(page, "setValue:forKey:", value, key);
    }
    return r_last_main_ok() && !b->failed ? page : 0;
}

static bool cyl_measure_turned(CylBuild *b, const CylHome *home, const CylLayout *now,
                               NSDictionary<NSNumber *, NSArray<NSValue *> *> *nowPages, CylLayout *layout,
                               NSMutableDictionary<NSNumber *, NSArray<NSValue *> *> *pages, NSMutableArray<NSValue *> *cells, uint64_t *spares)
{
    const uint64_t portrait = UIInterfaceOrientationPortrait, landscape = UIInterfaceOrientationLandscapeRight;
    CGRect frame = CGRectZero;
    if (!r_msg2_main_struct_ret(home->folderView, "frame", &frame, sizeof(frame), NULL, 0, NULL, 0, NULL, 0, NULL, 0) ||
        frame.size.width < 100 || frame.size.height < 100) return false;
    const uint64_t orientation = frame.size.width > frame.size.height ? portrait : landscape;
    uint64_t lists = cyl_main(home->folderView, "iconListViews", 0, 0);
    const uint64_t count = cyl_send(lists, "count", 0, 0);
    uint64_t first = cyl_send(lists, "firstObject", 0, 0);
    static const char *const needed[] = { CYL_SPARE_INIT, "model", "layoutProvider", "iconLocation", "layout", "rectForIconAtIndex:" };
    for (size_t i = 0; i < sizeof(needed) / sizeof(needed[0]); i++) if (!r_responds(first, needed[i])) return false;
    uint64_t grid = cyl_main(first, "layout", 0, 0);
    CGRect bounds = CGRectZero;
    if (count < 1 || count > 64 || !r_responds(grid, "iconListSizeForOrientation:") ||
        !r_msg2_main_struct_ret(grid, "iconListSizeForOrientation:", &bounds.size, sizeof(bounds.size),
                                &orientation, sizeof(orientation), NULL, 0, NULL, 0, NULL, 0) ||
        bounds.size.width < 100 || bounds.size.height < 100) return false;

    layout->visible = cyl_pages_when_turned(home, orientation == landscape);
    layout->screenWidth = frame.size.height;
    // Half a screen, on a whole pixel.
    const double scale = UIScreen.mainScreen.scale;
    layout->step = layout->visible > 1 ? round(layout->screenWidth / layout->visible * scale) / scale : layout->screenWidth;
    layout->pageWidth = bounds.size.width;
    layout->inset = layout->visible > 1 ? (layout->step - bounds.size.width) / 2 : 0;
    layout->firstPage = now->firstPage;
    layout->lastPage = now->lastPage;

    uint64_t bytes = cyl_calloc(sizeof(bounds)), type = r_alloc_str(@encode(CGRect));
    uint64_t value = bytes && type && remote_write(bytes, &bounds, sizeof(bounds))
        ? cyl_keep(b, cyl_send(r_class("NSValue"), "valueWithBytes:objCType:", bytes, type)) : 0;
    if (bytes) r_free(bytes);
    if (type) r_free(type);
    *spares = cyl_list(b);
    if (!value || b->failed) return false;
    double name = 0;
    for (uint64_t i = 0; i < count; i++) {
        uint64_t list = cyl_send(lists, "objectAtIndex:", i, 0);
        CGPoint middle = CGPointZero;
        if (!r_msg2_main_struct_ret(list, "center", &middle, sizeof(middle), NULL, 0, NULL, 0, NULL, 0, NULL, 0)) return false;
        uint64_t spare = cyl_spare_page(b, list, orientation, value);
        if (!spare) return false;
        cyl_send(*spares, "addObject:", spare, 0);
        NSNumber *page = @((long)floor(middle.x / now->step));
        if (!name) name = cyl_name_height(list, nowPages[page]);
        NSArray<NSValue *> *icons = cyl_page_icons(spare, name);
        if (!icons) return false;
        pages[page] = icons;
    }
    cyl_read_geometry(layout, *spares, count, pages, bounds.size.height, frame.size.width, cells);
    return !b->failed;
}

bool cyl_read_turned(const CylHome *home, const CylLayout *now, NSDictionary<NSNumber *, NSArray<NSValue *> *> *nowPages, int slot,
                     CylLayout *layout, NSMutableDictionary<NSNumber *, NSArray<NSValue *> *> *pages,
                     NSMutableArray<NSValue *> *cells)
{
    memset(layout, 0, sizeof(*layout));
    layout->slot = slot;
    if (!cyl_pages_when_turned(home, true)) return false;
    CylBuild build = {0}, *b = &build;
    b->keep = cyl_send(r_class("NSMutableArray"), "new", 0, 0);
    b->cells = cyl_calloc(8 * (C_COUNT + 1));
    uint64_t spares = 0;
    const bool ok = r_is_objc_ptr(b->keep) && b->cells && cyl_measure_turned(b, home, now, nowPages, layout, pages, cells, &spares);
    if (!ok) printf("[CYLINDER] the other orientation's layout could not be read\n");
    // Views go on the main thread.
    if (spares) cyl_main(spares, "removeAllObjects", 0, 0);
    if (r_is_objc_ptr(b->keep)) { cyl_main(b->keep, "removeAllObjects", 0, 0); r_release(b->keep); }
    if (b->cells) r_free(b->cells);
    return ok;
}

#pragma mark - Apply

static bool cyl_apply_layout(NSArray<NSString *> *effects, const CylHome *home, const CylLayout *layout,
                             NSDictionary<NSNumber *, NSArray<NSValue *> *> *pages, NSArray<NSValue *> *cells, uint64_t handling)
{
    const CylGeometry g = layout->geometry;
    printf("[CYLINDER] pages %ld-%ld, %.1f x %.1f, grid %ld x %ld\n", layout->firstPage, layout->lastPage,
           g.page.width, g.page.height, g.columns, g.rows);
    if (layout->visible > 1)
        printf("[CYLINDER] %d pages side by side, %.1f apart, on %.1f\n", layout->visible, layout->step, layout->screenWidth);
    if (g.cellPitch.height > 0)
        printf("[CYLINDER] first cell at %.1f, %.1f, next ones %.1f and %.1f further\n", g.firstCell.x, g.firstCell.y,
               g.cellPitch.width, g.cellPitch.height);
    bool perIcon = false, tilts = false;
    NSString *problem = nil;
    NSDictionary *table = cyl_bake(effects, *layout, pages, cells, &perIcon, &tilts, &problem);
    if (table.count == 0 || table.count > CYL_MAX_ANIMATIONS) {
        if (problem) printf("[CYLINDER] %s\n", problem.UTF8String);
        log_user("[CYLINDER] %s\n", table.count ? "Too many icons for this effect; pick one that moves whole pages, like Cube."
                                 : problem ? "This effect doesn't work with your home screen; pick another one."
                                           : "This effect has nothing to move here; pick another one.");
        return false;
    }
    return cyl_install(home, table, layout, perIcon, tilts, handling);
}

static bool cyl_apply_home(NSArray<NSString *> *effects, const CylHome *home)
{
    if (!cyl_remove(home)) {
        log_user("[CYLINDER] The previous effect couldn't be removed. Respring, then run again.\n");
        return false;
    }

    // Build the icons of every page before their places are read.
    uint64_t handling = cyl_main(home->folderView, "iconVisibilityHandling", 0, 0) & 0xff;
    if (!r_last_main_ok()) return false;
    if (handling > CYL_ALL_PAGES_VISIBLE || (home->scene && handling == CYL_ALL_PAGES_VISIBLE)) handling = 1;
    if (!home->dark) cyl_main(home->folderView, "setIconVisibilityHandling:", CYL_ALL_PAGES_VISIBLE, 0);
    uint64_t lists = cyl_main(home->folderView, "iconListViews", 0, 0);
    cyl_main(lists, "makeObjectsPerformSelector:", r_sel("layoutIconsIfNeeded"), 0);

    CylLayout layout, turned;
    NSMutableDictionary<NSNumber *, NSArray<NSValue *> *> *pages = [NSMutableDictionary dictionary], *turnedPages = [NSMutableDictionary dictionary];
    NSMutableArray<NSValue *> *cells = [NSMutableArray array], *turnedCells = [NSMutableArray array];
    bool ok = r_last_main_ok() && cyl_read_layout(home, 0, &layout, pages, cells);
    if (!ok) log_user("[CYLINDER] The home screen's layout could not be read. Nothing changed.\n");
    // The one for now comes last: its icons are the ones on the screen.
    if (ok && cyl_read_turned(home, &layout, pages, 1, &turned, turnedPages, turnedCells) &&
        !cyl_apply_layout(effects, home, &turned, turnedPages, turnedCells, handling))
        log_user("[CYLINDER] On the inner screen the effect only works the way the phone is held now.\n");
    ok = ok && cyl_apply_layout(effects, home, &layout, pages, cells, handling);
    if (!ok) {
        cyl_remove(home);
        cyl_main(home->folderView, "setIconVisibilityHandling:", handling, 0);
        return false;
    }
    return true;
}

bool cylinder_apply_in_session(NSString *setting)
{
    NSArray<NSString *> *effects = cyl_chosen(setting);
    CylHome homes[8];
    int count = cyl_find_homes(homes, 8);
    if (count == 0) {
        log_user("[CYLINDER] The home screen could not be found on this iOS build. Nothing changed.\n");
        return false;
    }

    if (count > 1) {
        for (int i = 0; i < count; i++) {
            uint64_t scene = cyl_main(cyl_main(homes[i].folderView, "window", 0, 0), "windowScene", 0, 0);
            if (!r_responds(scene, "activationState")) continue;
            homes[i].scene = scene;
            homes[i].dark = (long)cyl_main(scene, "activationState", 0, 0) == UISceneActivationStateBackground;
            cyl_remove(&homes[i]);
        }
        usleep((useconds_t)(CYL_HANDOVER_DELAY * 1e6));
    }

    int applied = 0;
    for (int i = 0; i < count; i++) {
        if (cyl_apply_home(effects, &homes[i])) applied++;
    }
    if (applied == 0) return false;
    if (applied < count) {
        log_user("[CYLINDER] The effect was not taken by every home screen. Try again, or respring first.\n");
    }
    log_user("[CYLINDER] %s is on. Swipe between home screen pages.\n", cylinder_effect_summary(setting).UTF8String);
    return true;
}

bool cylinder_stop_in_session(void)
{
    CylHome homes[8];
    int count = cyl_find_homes(homes, 8);
    if (count == 0) return false;
    bool had = false, ok = true;
    for (int i = 0; i < count; i++) {
        for (int slot = 0; slot < CYL_SLOTS; slot++) had = had || cyl_state(&homes[i], slot) != 0;
        if (!cyl_remove(&homes[i])) ok = false;
    }
    if (!ok) log_user("[CYLINDER] The effect couldn't be removed cleanly; a respring clears it.\n");
    else if (had) log_user("[CYLINDER] Pages scroll normally again.\n");
    return ok;
}

void cylinder_forget_remote_state(void)
{
    // Nothing is cached in Cyanide; the state lives on SpringBoard's own layer.
}
