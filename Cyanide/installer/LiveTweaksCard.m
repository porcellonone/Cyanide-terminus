//
//  LiveTweaksCard.m
//  Cyanide
//

#import "LiveTweaksCard.h"
#import "PackageQueue.h"
#import "../SettingsViewController.h"
#import "../Localization/CyanideLanguage.h"

@implementation LiveTweaksCard {
    UIStackView *_rows;
    UILabel *_title, *_detail;
    BOOL _disconnecting;
    NSArray<NSDictionary<NSString *, NSString *> *> *_tweaks;
}

- (instancetype)initWithFrame:(CGRect)frame
{
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    self.layer.cornerRadius = 16.0;
    self.layer.cornerCurve = kCACornerCurveContinuous;

    UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"dot.radiowaves.left.and.right"]];
    icon.preferredSymbolConfiguration = [UIImageSymbolConfiguration configurationWithTextStyle:UIFontTextStyleHeadline];
    icon.tintColor = UIColor.systemGreenColor;
    [icon setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [icon setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    _title = [self label:@"Live tweaks running" style:UIFontTextStyleHeadline color:UIColor.labelColor];
    _detail = [self label:@"They stop when you close Cyanide." style:UIFontTextStyleFootnote color:UIColor.secondaryLabelColor];
    UIStackView *head = [[UIStackView alloc] initWithArrangedSubviews:@[
        icon, _title ]];
    head.spacing = 8.0;
    head.alignment = UIStackViewAlignmentCenter;

    _rows = [[UIStackView alloc] init];
    _rows.axis = UILayoutConstraintAxisVertical;

    UIStackView *all = [[UIStackView alloc] initWithArrangedSubviews:@[
        head, _detail, _rows ]];
    all.translatesAutoresizingMaskIntoConstraints = NO;
    all.axis = UILayoutConstraintAxisVertical;
    all.spacing = 4.0;
    [self addSubview:all];
    NSLayoutConstraint *bottom = [all.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-10.0];
    bottom.priority = UILayoutPriorityRequired - 1;   // against a table header's first, provisional height
    [NSLayoutConstraint activateConstraints:@[
        [all.topAnchor constraintEqualToAnchor:self.topAnchor constant:14.0],
        [all.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:16.0],
        [all.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-16.0],
        bottom,
    ]];

    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSNotificationName name in @[ PackageQueueDidChangeNotification, kSettingsActionsDidCompleteNotification,
                                       UIApplicationDidBecomeActiveNotification ])
        [center addObserver:self selector:@selector(refresh) name:name object:nil];
    [self refresh];
    return self;
}

- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }

- (BOOL)hasTweaks { return _tweaks.count > 0 || _disconnecting; }

- (UILabel *)label:(NSString *)text style:(UIFontTextStyle)style color:(UIColor *)color
{
    UILabel *label = [[UILabel alloc] init];
    label.text = text;
    label.font = [UIFont preferredFontForTextStyle:style];
    label.adjustsFontForContentSizeCategory = YES;
    label.textColor = color;
    label.numberOfLines = 0;
    return label;
}

- (void)refresh
{
    NSArray *tweaks = settings_running_live_tweaks();
    const BOOL disconnecting = settings_live_tweaks_disconnecting() && !tweaks.count;
    if ([tweaks isEqualToArray:_tweaks] && disconnecting == _disconnecting) return;
    _disconnecting = disconnecting;
    _title.text = disconnecting ? @"Disconnecting from SpringBoard" : @"Live tweaks running";
    _detail.text = disconnecting ? @"Stay in Cyanide until it's done." : @"They stop when you close Cyanide.";
    _tweaks = [tweaks copy];
    for (UIView *row in _rows.arrangedSubviews) [row removeFromSuperview];
    for (NSDictionary<NSString *, NSString *> *tweak in _tweaks) [_rows addArrangedSubview:[self rowForTweak:tweak]];
    if (self.onChange) self.onChange(self);
}

- (UIView *)rowForTweak:(NSDictionary<NSString *, NSString *> *)tweak
{
    NSString *name = tweak[@"name"], *key = tweak[@"key"];
    UIButton *off = [UIButton buttonWithType:UIButtonTypeSystem];
    [off setTitle:@"Turn Off" forState:UIControlStateNormal];
    off.titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    off.titleLabel.adjustsFontForContentSizeCategory = YES;
    off.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", CyanideLocalized(@"Turn Off"), CyanideLocalized(name)];
    [off setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [off setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    // The row goes away with the notification this posts.
    [off addAction:[UIAction actionWithHandler:^(UIAction *action) {
        ((UIButton *)action.sender).enabled = NO;
        settings_turn_off_running_live_tweak(key);
    }] forControlEvents:UIControlEventTouchUpInside];

    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[
        [self label:name style:UIFontTextStyleBody color:UIColor.labelColor], off ]];
    row.spacing = 12.0;
    row.alignment = UIStackViewAlignmentCenter;
    [row.heightAnchor constraintGreaterThanOrEqualToConstant:44.0].active = YES;
    return row;
}

@end
