//
//  FoldEffectsViewController.m
//  Cyanide
//
//  Copyright (C) 2026 George Barnes (ossieandco), https://github.com/ossieandco
//  Part of Cyanide, licensed under AGPL-3.0. See LICENSE.
//
//  See FoldEffectsViewController.h.
//

#import "FoldEffectsViewController.h"
#import "tweaks/foldfx.h"
#import "tweaks/foldfx_effects.h"

#pragma mark - Preview

// The inner screen with two pages of made-up icons, folded and opened over and over.
@interface CYFoldPreview : UIView
- (void)play:(NSString *)effect;
@end

@implementation CYFoldPreview {
    UIView *_screen;
    NSArray<UIView *> *_icons;
}

static const CGFloat kWidth = 280, kHeight = 197, kIcon = 17, kColumn = 26, kRow = 28;
static const int kSteps = 48;

- (instancetype)initWithFrame:(CGRect)frame
{
    self = [super initWithFrame:frame];
    if (!self) return nil;
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = @"Preview of the fold effect";
    _screen = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kWidth, kHeight)];
    _screen.backgroundColor = [UIColor colorWithRed:0.10 green:0.12 blue:0.24 alpha:1];
    _screen.layer.cornerRadius = 20;
    _screen.layer.cornerCurve = kCACornerCurveContinuous;
    _screen.clipsToBounds = YES;
    [self addSubview:_screen];
    UIView *hinge = [[UIView alloc] initWithFrame:CGRectMake(kWidth / 2 - 0.5, 0, 1, kHeight)];
    hinge.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    [_screen addSubview:hinge];

    NSMutableArray<UIView *> *icons = [NSMutableArray array];
    for (int half = 0; half < 2; half++) {
        const CGFloat left = kWidth * (half ? 0.75 : 0.25) - 1.5 * kColumn, top = (kHeight - 5 * kRow) / 2;
        for (int i = 0; i < 24; i++) {
            // One widget, where four icons would be.
            const bool widget = half == 0 && i == 0;
            if (half == 0 && (i == 1 || i == 4 || i == 5)) continue;
            const CGFloat size = widget ? kIcon + kColumn : kIcon;
            UIView *icon = [[UIView alloc] initWithFrame:CGRectMake(0, 0, size, size)];
            icon.center = CGPointMake(left + (i % 4 + (widget ? 0.5 : 0)) * kColumn, top + (i / 4 + (widget ? 0.5 : 0)) * kRow);
            icon.backgroundColor = [UIColor colorWithHue:fmod(0.58 * half + 0.035 * i, 1) saturation:0.6 brightness:0.95 alpha:1];
            icon.layer.cornerRadius = widget ? 8 : 4;
            icon.layer.cornerCurve = kCACornerCurveContinuous;
            icon.layer.allowsEdgeAntialiasing = YES;
            [_screen addSubview:icon];
            [icons addObject:icon];
        }
    }
    _icons = icons;
    return self;
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    _screen.center = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
}

- (void)play:(NSString *)effect
{
    const NSUInteger index = [foldfx_all_effects() indexOfObject:effect];
    for (UIView *icon in _icons) {
        [icon.layer removeAllAnimations];
        // Reduce Motion: a still picture.
        if (index == NSNotFound || UIAccessibilityIsReduceMotionEnabled()) continue;
        const FoldPlace place = {
            .a = icon.center.x - kWidth / 2, .b = icon.center.y - kHeight / 2,
            .w = icon.bounds.size.width, .h = icon.bounds.size.height,
            .halfA = kWidth / 2, .halfB = kHeight / 2, .column = kColumn,
        };
        NSMutableArray *moves = [NSMutableArray array], *fades = [NSMutableArray array];
        for (int i = 0; i <= kSteps; i++) {
            double alpha = 1;
            [moves addObject:[NSValue valueWithCATransform3D:fold_transform((int)index, (double)i / kSteps, &place, &alpha)]];
            [fades addObject:@(alpha)];
        }
        CAKeyframeAnimation *move = [CAKeyframeAnimation animationWithKeyPath:@"transform"];
        move.values = moves;
        CAKeyframeAnimation *fade = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
        fade.values = fades;
        CAAnimationGroup *fold = [CAAnimationGroup animation];
        fold.animations = @[move, fade];
        fold.duration = move.duration = fade.duration = 1;
        fold.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        fold.autoreverses = YES;
        fold.repeatCount = HUGE_VALF;
        fold.speed = 0.55;
        [icon.layer addAnimation:fold forKey:@"fold"];
    }
}

@end

#pragma mark - List

@implementation FoldEffectsViewController {
    void (^_onChange)(NSString *);
    NSString *_chosen;
    CYFoldPreview *_preview;
}

- (instancetype)initWithEffect:(NSString *)effect onChange:(void (^)(NSString *))onChange
{
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (!self) return nil;
    self.title = @"Fold Effect";
    _onChange = [onChange copy];
    _chosen = [foldfx_all_effects() containsObject:effect ?: @""] ? effect : foldfx_all_effects().firstObject;
    return self;
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    _preview = [[CYFoldPreview alloc] initWithFrame:CGRectMake(0, 0, 320, kHeight + 32)];
    self.tableView.tableHeaderView = _preview;
}

- (void)viewWillAppear:(BOOL)animated
{
    [super viewWillAppear:animated];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(playChosen)
                                               name:UIApplicationWillEnterForegroundNotification object:nil];
    [self playChosen];
}

- (void)viewDidDisappear:(BOOL)animated
{
    [super viewDidDisappear:animated];
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)playChosen { [_preview play:_chosen]; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
    return (NSInteger)foldfx_all_effects().count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"effect"]
        ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"effect"];
    NSString *name = foldfx_all_effects()[indexPath.row];
    cell.textLabel.text = name;
    cell.detailTextLabel.text = foldfx_effect_about(name);
    cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    cell.detailTextLabel.numberOfLines = 0;
    cell.accessoryType = [name isEqualToString:_chosen] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    _chosen = foldfx_all_effects()[indexPath.row];
    [self playChosen];
    [tableView reloadData];
    if (_onChange) _onChange(_chosen);
}

@end
