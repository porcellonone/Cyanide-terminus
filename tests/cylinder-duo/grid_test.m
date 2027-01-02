// An icon that is moved to a place no page used before must get its effect: every
// place of the grid is baked, not only those with an icon. Shares find_test.m's
// stand-ins.
#define main find_test_main
#import "find_test.m"
#undef main

@implementation CylTrack @end
@implementation CylRecording @end
// One track for each icon, that fades it.
static CylRecording *record(NSArray<NSValue *> *icons)
{
    NSMutableArray *tracks = [NSMutableArray array];
    for (NSUInteger i = 0; i < icons.count; i++) {
        CylTrack *track = [CylTrack new];
        track.fade = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
        track.fade.values = @[@0, @1, @0]; track.fade.keyTimes = @[@0, @.5, @1];
        [tracks addObject:track];
    }
    CylRecording *r = [CylRecording new];
    [r setValue:tracks forKey:@"icons"];
    return r;
}

static const double kPitchX = 72.7, kPitchY = 82.7;
static double pixel(double v) { return round(v * 3) / 3; }
static CGPoint origin(long c, long r) { return CGPointMake(pixel(45 + (c - 1) * kPitchX), pixel(134 + (r - 1) * kPitchY)); }

typedef struct { uint64_t a, b; } Cell;
@interface GridList : NSObject @property bool rowFirst; @end
@implementation GridList
- (CGPoint)originForIconAtCoordinate:(Cell)c { return self.rowFirst ? origin(c.b, c.a) : origin(c.a, c.b); }
@end

// The view of a scaled icon keeps its size, around the middle of what is shown.
static const double kShown = 58 + 2 / 3.0;
static CGRect view(long c, long r, double size)
{
    const CGPoint o = origin(c, r);
    return CGRectMake(o.x + (kShown - size) / 2, o.y + (kShown - size) / 2, size, size);
}

int main(void)
{
    @autoreleasepool {
        gRecord = record;
        for (int kind = 0; kind < 4; kind++) {
            const bool rowFirst = kind & 1;
            const double size = kind & 2 ? 68 : kShown;
            // Two pages with five of six rows, one icon missing on the first.
            NSMutableArray *one = [NSMutableArray array], *two = [NSMutableArray array];
            for (long i = 0; i < 25; i++) {
                NSValue *icon = [NSValue valueWithCGRect:view(i % 5 + 1, i / 5 + 1, size)];
                if (i != 7) [one addObject:icon];
                [two addObject:icon];
            }
            CylLayout layout = { .firstPage = 1, .lastPage = 2, .screenWidth = 440, .step = 440, .visible = 1 };
            layout.geometry.columns = 5; layout.geometry.rows = 6;
            GridList *list = [GridList new];
            list.rowFirst = rowFirst;
            NSArray *lists = @[list, list];
            NSMutableArray<NSValue *> *cells = [NSMutableArray array];
            cyl_read_grid((uint64_t)(__bridge void *)lists, 2, &layout.geometry, @[one, two], cells);
            CHECK(cells.count == 30, "SpringBoard is asked for all 30 places (%d)", kind);
            CHECK(cyl_free_places(cells, two, CGSizeMake(size, size)).count == 5, "only the empty row is new, also with scaled icons (%d)", kind);

            bool perIcon = false, tilts = false;
            NSString *problem = nil;
            NSDictionary *pages = @{ @1: one, @2: two };
            NSDictionary *table = cyl_bake(@[@"x"], layout, pages, cells, &perIcon, &tilts, &problem);
            bool all = true, rounded = true;
            for (long page = 1; page <= 2 + CYL_SPARE_PAGES; page++)
                for (long i = 0; i < 30; i++) {
                    const CGRect v = view(i % 5 + 1, i / 5 + 1, size);
                    all = all && table[@(cyl_key(CGRectGetMidX(v), CGRectGetMidY(v), page))];
                    if (i >= 25) rounded = rounded && table[@(cyl_key(CGRectGetMidX(v), CGRectGetMidY(v) + 1 / 3.0, page))]
                                                   && table[@(cyl_key(CGRectGetMidX(v), CGRectGetMidY(v) - 1 / 3.0, page))];
                }
            CHECK(perIcon && all, "an effect for every place of every page, also in an empty row (%d)", kind);
            CHECK(rounded, "also a pixel next to it (%d)", kind);

            table = cyl_bake(@[@"x"], layout, pages, @[], &perIcon, &tilts, &problem);
            CHECK(table.count == 100, "without a known grid, for those in use (%d)", kind);
            layout.lastPage = 90;
            table = cyl_bake(@[@"x"], layout, pages, cells, &perIcon, &tilts, &problem);
            CHECK(table.count <= CYL_MAX_ANIMATIONS, "empty places never make it too many (%d)", kind);
        }
        return gFailures ? 1 : 0;
    }
}
