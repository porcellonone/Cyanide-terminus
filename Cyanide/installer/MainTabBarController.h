//
//  MainTabBarController.h
//  Cyanide
//
//  Hosts the QueuePopupBar above the system tab bar, and opens the queue in a
//  sheet from it. On a phone in landscape, SideTabBar takes the place of both.
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface MainTabBarController : UITabBarController
// Suppresses/restores the queue popup bar (used by pushed full-screen views
// such as the Process Viewer so the banner doesn't float above them).
- (void)setPopupBarSuppressed:(BOOL)suppressed;
// The queue, or the run going on in it, in a sheet.
- (void)showQueueReview;
@end

NS_ASSUME_NONNULL_END
