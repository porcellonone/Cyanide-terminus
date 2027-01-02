#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Diagnostics for the Hotspot TTL test. The iPhone cannot measure a separate
/// tethered client's traffic, so this screen measures the phone's own
/// connection and explains how to run the matching test on a tethered client.
@interface HotspotDiagnosticsViewController : UIViewController

- (instancetype)initWithIPv4TTL:(int32_t)ttl
                    ipv6HopLimit:(int32_t)hopLimit
                     autoApplyOn:(BOOL)autoApplyOn
                     profileName:(NSString *)profileName NS_DESIGNATED_INITIALIZER;

- (instancetype)initWithNibName:(nullable NSString *)nibNameOrNil
                         bundle:(nullable NSBundle *)nibBundleOrNil NS_UNAVAILABLE;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;

@end

NS_ASSUME_NONNULL_END
