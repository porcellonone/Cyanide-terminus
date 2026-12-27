//
//  main.m
//  Cyanide
//
//  Created by seo on 3/24/26.
//

#import <UIKit/UIKit.h>
#import "AppDelegate.h"
#import "Localization/CyanideLanguage.h"
#import "SettingsViewController.h"
#import "kexploit/terminus_backend.h"
#import "kexploit/terminus_prober.h"

#pragma mark - Unsupported device / iOS version

// On an unsupported iOS version or device nothing of Cyanide runs: not the
// app delegate (exploit auto-run, kernel setup), not the settings screen.
// Only this screen, with the reason. The app is built for iOS 16 and up so
// iOS 16 gets here at all (frameworks newer than that are linked weakly);
// installers that skip the minimum version check let it install there, and
// it used to crash at launch.

@interface CYUnsupportedViewController : UIViewController
@end

@implementation CYUnsupportedViewController

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;

    UIImageView *icon = [[UIImageView alloc] initWithImage:
        [UIImage systemImageNamed:@"exclamationmark.triangle.fill"
                withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:44]]];
    icon.tintColor = UIColor.systemOrangeColor;

    UILabel *title = [UILabel new];
    title.text = @"Not Supported";
    title.font = [UIFont preferredFontForTextStyle:UIFontTextStyleTitle2];
    title.adjustsFontForContentSizeCategory = YES;

    UILabel *message = [UILabel new];
    message.text = [settings_unsupported_message() stringByAppendingString:
                    settings_unsupported_may_change()
                        ? @"\n\nCyanide can't run on this device yet."
                        : @"\n\nCyanide can't run here. Please uninstall it."];
    message.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    message.adjustsFontForContentSizeCategory = YES;
    message.textColor = UIColor.secondaryLabelColor;
    message.textAlignment = NSTextAlignmentCenter;
    message.numberOfLines = 0;

    NSMutableArray<UIView *> *views = [@[ icon, title, message ] mutableCopy];
    if (settings_unsupported_may_change()) {
        // iOS 27: support is added per device/build. Let the owner hand a
        // contributor exactly what is needed to fetch the right kernelcache
        // (model, build, kernel version). Reads sysctls only; no kernel access.
        UIButton *share = [UIButton buttonWithType:UIButtonTypeSystem];
        UIButtonConfiguration *cfg = [UIButtonConfiguration tintedButtonConfiguration];
        cfg.title = @"Share Device Info";
        cfg.image = [UIImage systemImageNamed:@"square.and.arrow.up"];
        cfg.imagePadding = 6;
        share.configuration = cfg;
        [share addTarget:self action:@selector(shareDeviceInfo:)
        forControlEvents:UIControlEventTouchUpInside];

        UILabel *hint = [UILabel new];
        hint.text = @"Attach it to a \"Device profile request\" issue on "
                     "GitHub so offsets for this device can be prepared.";
        hint.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
        hint.adjustsFontForContentSizeCategory = YES;
        hint.textColor = UIColor.tertiaryLabelColor;
        hint.textAlignment = NSTextAlignmentCenter;
        hint.numberOfLines = 0;
        [views addObjectsFromArray:@[ share, hint ]];
    }

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:views];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.spacing = 12;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:stack];
    UILayoutGuide *g = self.view.readableContentGuide;
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:g.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:g.trailingAnchor],
        [stack.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
    ]];
}

- (void)shareDeviceInfo:(UIButton *)sender
{
    NSString *info = TerminusProberGenerateDeviceInfo();
    UIActivityViewController *sheet =
        [[UIActivityViewController alloc] initWithActivityItems:@[ info ]
                                          applicationActivities:nil];
    sheet.popoverPresentationController.sourceView = sender;
    sheet.popoverPresentationController.sourceRect = sender.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}

@end

@interface CYUnsupportedSceneDelegate : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation CYUnsupportedSceneDelegate

- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options
{
    if (![scene isKindOfClass:UIWindowScene.class]) return;
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    self.window.rootViewController = [CYUnsupportedViewController new];
    [self.window makeKeyAndVisible];
}

@end

@interface CYUnsupportedAppDelegate : UIResponder <UIApplicationDelegate>
@end

@implementation CYUnsupportedAppDelegate

// Replaces the Info.plist scene configuration (Cyanide's SceneDelegate).
- (UISceneConfiguration *)application:(UIApplication *)application
configurationForConnectingSceneSession:(UISceneSession *)session
                              options:(UISceneConnectionOptions *)options
{
    UISceneConfiguration *config = [[UISceneConfiguration alloc] initWithName:nil sessionRole:session.role];
    config.delegateClass = CYUnsupportedSceneDelegate.class;
    return config;
}

@end

int main(int argc, char * argv[]) {
    // Persistent Terminus helper process: the same binary, no UIKit, owns the
    // ANE/KRW and serves the narrow backend interface to the app process.
    if (terminus_backend_helper_process_requested(argc, argv)) {
        int helperStatus = 0;
        @autoreleasepool {
            helperStatus = terminus_backend_helper_process_main(argc, argv);
        }
        return helperStatus;
    }
    @autoreleasepool {
        CyanideLanguageInstall();
    }
    // Round 31: FIRST executable statement — before UIApplicationMain, before
    // any app code. If the black-screen-with-no-headers failure reproduces,
    // this line existing (with a NEW pid) proves a fresh process spawned and
    // the wedge is later; its absence proves SpringBoard never spawned one.
    cyanide_launch_trace("main: entry");
    NSString * appDelegateClassName;
    @autoreleasepool {
        // Setup code that might create autoreleased objects goes here.
        appDelegateClassName = settings_device_supported()
            ? NSStringFromClass([AppDelegate class])
            : NSStringFromClass([CYUnsupportedAppDelegate class]);
    }
    return UIApplicationMain(argc, argv, nil, appDelegateClassName);
}
