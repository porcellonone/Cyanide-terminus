// iPhone Duo's inner screen shows two pages and turns one at a time (issue 305).
// Checks how far apart pages are taken to be, and that a page which crosses the
// screen moves with the others and ends in place. Shares find_test.m's stand-ins.
#define main find_test_main
#import "find_test.m"
#undef main

@implementation CylTrack @end   // cylinder_recorder.m's, which isn't part of this

static CAKeyframeAnimation *keys(NSArray *values, NSArray *times)
{
    CAKeyframeAnimation *a = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
    a.values = values; a.keyTimes = times;
    return a;
}

// The value at a scroll offset, as Core Animation would blend it.
static int gVisible = 1;
static double at(CAAnimation *animation, double offset)
{
    CAKeyframeAnimation *a = (id)animation;
    const double t = (offset + cyl_ahead(a.duration / (gVisible + 1), gVisible) - (a.beginTime - 0.001)) / a.duration;
    if (t < 0 || t > 1) return -1;
    for (NSUInteger i = 1; i < a.keyTimes.count; i++) {
        const double t0 = a.keyTimes[i - 1].doubleValue, t1 = a.keyTimes[i].doubleValue;
        if (t > t1 || t1 == t0) continue;
        const double v0 = [a.values[i - 1] doubleValue], v1 = [a.values[i] doubleValue];
        return v0 + (v1 - v0) * (t - t0) / (t1 - t0);
    }
    return [a.values.lastObject doubleValue];
}

static bool near(double a, double b) { return fabs(a - b) < 1e-6; }

// Turns by `angle` as the page comes in and again as it leaves.
static CAKeyframeAnimation *turning(double angle)
{
    CAKeyframeAnimation *a = [CAKeyframeAnimation animationWithKeyPath:@"transform"];
    NSMutableArray *values = [NSMutableArray array], *times = [NSMutableArray array];
    for (int i = -20; i <= 20; i++) {
        [values addObject:[NSValue valueWithCATransform3D:CATransform3DMakeRotation(angle * i / 20, 0, 0, 1)]];
        [times addObject:@((i + 20) / 40.0)];
    }
    a.values = values; a.keyTimes = times; a.additive = YES;
    return a;
}

static double angle_at(CAKeyframeAnimation *a, double time)
{
    const CATransform3D t = [cyl_value_at(a, time) CATransform3DValue];
    return fmod(atan2(t.m12, t.m11) + 4 * M_PI, 2 * M_PI);
}
static bool same_angle(double a, double b) { return fabs(remainder(a - b, 2 * M_PI)) < 0.02; }

@interface TwoPageFolder : NSObject @end
@implementation TwoPageFolder
- (CGPoint)_scrollOffsetForPageAtIndex:(long long)page { return CGPointMake((page - 100) * 475.5, 0); }
@end

int main(void)
{
    @autoreleasepool {
        CylLayout l = { .screenWidth = 440 };
        CHECK(cyl_read_steps(&l, @[@660, @1100, @1540], 440, 440) && l.visible == 1 && l.step == 440, "iPhone: a turn is the screen's width");
        l = (CylLayout){ .screenWidth = 1032 };
        CHECK(cyl_read_steps(&l, @[@516, @1580], 1032, 1064) && l.visible == 1 && l.step == 1032, "a gap between full pages changes nothing");
        l = (CylLayout){ .screenWidth = 790 };
        CHECK(cyl_read_steps(&l, @[@987.5, @197.5, @592.5], 395, 395) && l.visible == 2 && l.step == 395, "Duo: two pages, half a screen a turn");
        l = (CylLayout){ .screenWidth = 790 };
        CHECK(cyl_read_steps(&l, @[@190, @600], 380, 410) && l.visible == 2 && l.step == 410, "and with a gap between them");
        l = (CylLayout){ .screenWidth = 790 };
        CHECK(cyl_read_steps(&l, @[@197.5], 395, 0) && l.visible == 2, "and with a single page");
        l = (CylLayout){ .screenWidth = 790 };
        CHECK(!cyl_read_steps(&l, @[@197.5, @592.5], 395, 200), "not while a page is between places");
        l = (CylLayout){ .screenWidth = 1000 };
        CHECK(!cyl_read_steps(&l, @[@200, @600], 400, 0), "not if pages don't come out even");

        NSArray *values = @[@0, @1, @0], *times = @[@0, @.5, @1];
        CylTrack *track = [CylTrack new];
        track.fade = keys(values, times);
        cyl_cross(track.fade, 1, cyl_crossing(@[track]));
        CHECK([track.fade.values isEqual:values] && [track.fade.keyTimes isEqual:times], "one page to a screen: nothing changes");
        CAAnimation *a = cyl_animation(track, 3, 400, 1);
        CHECK(near(at(a, 800), 0) && near(at(a, 1200), 1) && near(at(a, 1600), 0), "in place once");
        // Core Animation draws nothing in a layer whose time is negative, and the
        // left end can be pulled aside by up to a page.
        for (int visible = 1; visible <= 2; visible++) {
            CAAnimation *first = cyl_animation(track, 0, 400, visible);
            CHECK(-399 + cyl_ahead(400, visible) > 0 && first.beginTime != 0, "the first page is still drawn while it is pulled aside");
        }
        CHECK(near(at(cyl_animation(track, 0, 400, 1), -200), .5), "and moves then");
        gVisible = 2;

        for (int cut = 0; cut < 3; cut++) {
            track.fade = cut == 0 ? keys(values, times)
                       : cut == 1 ? keys(@[@0, @.6, @.4, @0], @[@0, @.5, @.5, @1])      // a cut in the middle
                                  : keys(@[@0, @.9, @.9, @0], @[@0, @.45, @.55, @1]);   // no key there
            cyl_cross(track.fade, 2, cyl_crossing(@[track]));
            a = cyl_animation(track, 3, 400, 2);
            // First like the page that leaves meanwhile, then like the one that comes in.
            bool together = true;
            for (double x = 803; x < 1200; x += 7) together = together && fabs(at(a, x) - at(a, x < 1000 ? x + 400 : 1200 + (1200 - x))) < 1e-6;
            CHECK(together && at(a, 1000) < .7 && near(at(a, 800), cut == 1 ? .6 : 1) && near(at(a, 400), 0) && near(at(a, 1600), 0),
                  "moves with the others from the right half to the left (%d)", cut);
            bool sorted = true;
            for (NSUInteger i = 1; i < track.fade.keyTimes.count; i++) sorted = sorted && track.fade.keyTimes[i].doubleValue >= track.fade.keyTimes[i - 1].doubleValue;
            CHECK(sorted && track.fade.values.count == track.fade.keyTimes.count, "its keyframes stay in order");
        }

        // A full turn is made with the page that leaves; two halves make one.
        track.fade = nil; track.move = turning(2 * M_PI);
        CHECK(cyl_crossing(@[track]) == CylCrossLeave, "a full turn");
        cyl_cross(track.move, 2, CylCrossLeave);
        bool same = true;
        for (double t = .02; t < 1; t += .05) same = same && same_angle(angle_at(track.move, (1 + t) / 3), angle_at(track.move, (2 + t) / 3));
        CHECK(same, "is the same on every page");
        track.move = turning(M_PI);
        CHECK(cyl_crossing(@[track]) == CylCrossBoth, "a half turn");
        cyl_cross(track.move, 2, CylCrossBoth);
        CHECK(same_angle(angle_at(track.move, 1.25 / 3), M_PI / 2) && same_angle(angle_at(track.move, 1.5 / 3), M_PI) &&
              same_angle(angle_at(track.move, 1.75 / 3), 3 * M_PI / 2) && same_angle(angle_at(track.move, 2.0 / 3), 0), "goes on to a full one");

        TwoPageFolder *folder = [TwoPageFolder new];
        CHECK(cyl_page_step((uint64_t)(__bridge void *)folder) == 475.5, "SpringBoard says how far a turn goes");
        CHECK(cyl_page_step((uint64_t)(__bridge void *)[NSObject new]) == 0, "or doesn't");
        return gFailures ? 1 : 0;
    }
}
