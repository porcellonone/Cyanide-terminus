// While icons are being edited, a swipe starts no effect. Runs the lists that
// cylinder.m builds for SpringBoard, on real layers and find_test.m's stand-ins.
#define main find_test_main
#import "find_test.m"
#undef main

@implementation CylTrack @end

@interface EditFolder : NSObject
@property (nonatomic) UIScrollView *scrollView;
@property (nonatomic) NSArray *iconListViews;
@property (nonatomic) long long iconVisibilityHandling;
@property (nonatomic, getter=isEditing) BOOL editing;
@end
@implementation EditFolder @end
@interface OldFolder : NSObject    // one that doesn't say whether it is edited
@property (nonatomic) UIScrollView *scrollView;
@property (nonatomic) NSArray *iconListViews;
@property (nonatomic) long long iconVisibilityHandling;
@end
@implementation OldFolder @end
@interface Link : NSObject
@property (nonatomic) BOOL enabled;
@end
@implementation Link @end

static uint64_t ptr(id o) { return (uint64_t)(__bridge void *)o; }

int main(void)
{
    @autoreleasepool {
        for (int old = 0; old < 2; old++) {
            UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 0, 400, 700)];
            UIView *page = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 400, 700)];
            [scroll addSubview:page];
            EditFolder *folder = old ? (id)[OldFolder new] : [EditFolder new];
            folder.scrollView = scroll; folder.iconListViews = @[page];
            Link *link = [Link new];
            CylHome home = { ptr(folder), ptr(scroll), ptr(scroll.layer), 700 };
            CylLayout layout = { .screenWidth = 400, .step = 400, .visible = 1 };
            CylBuild build = {0}, *b = &build;
            b->keep = cyl_send(r_class("NSMutableArray"), "new", 0, 0);
            b->cells = cyl_calloc(8 * (C_COUNT + 1));
            b->invoke = r_sel("invoke");
            b->none = cyl_keep(b, cyl_send(r_class("NSArray"), "array", 0, 0));
            NSDictionary *table = @{ @0.0: [CABasicAnimation animationWithKeyPath:@"opacity"] };
            NSMutableArray *nothing = [NSMutableArray array];
            uint64_t tick = cyl_run(b, ptr(nothing)), tickSet = cyl_inv(b, 0, "setValue:forKey:", "v@:@@", cyl_keep(b, cyl_number(5)), cyl_string(b, "timeOffset"));
            uint64_t shown[3] = {0}, runs[4] = {0}, bind = 0, tidy = 0, finish = 0;
            cyl_build_lists(b, &home, ptr(table), ptr(link), tick, tickSet, &layout, false, false, 1, runs, &bind, &tidy, &finish, shown);
            CHECK(!b->failed, "the lists are built");
            if (!old) folder.editing = YES;
            cyl_invoke(runs[3]);
            CHECK(page.layer.speed == 0 && [page.layer animationForKey:@"cyanideCylinder"], "installing works while editing");
            cyl_invoke(finish);
            for (int i = 0; i < 2; i++) {
                if (!old) {
                    folder.editing = YES;
                    cyl_invoke(runs[i]);
                    CHECK(page.layer.speed == 1 && !link.enabled, "no effect while editing (%d)", i);
                    folder.editing = NO;
                }
                cyl_invoke(runs[i]);
                CHECK(page.layer.speed == 0 && link.enabled && [page.layer animationForKey:@"cyanideCylinder"], "an effect %s (%d)", old ? "if it can't be told" : "after it", i);
                // Editing can begin in a swipe: it still has to let go.
                if (!old) folder.editing = YES;
                cyl_invoke(finish);
                CHECK(page.layer.speed == 1 && !link.enabled, "a swipe that began lets go (%d)", i);
            }
            cyl_send(tidy, "invoke", 0, 0);
            cyl_main(r_class("NSObject"), "cancelPreviousPerformRequestsWithTarget:", tidy, 0);
        }
        return gFailures ? 1 : 0;
    }
}
