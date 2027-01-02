//
//  LiveTweaksCard.h
//  Cyanide
//
//  Which live tweaks are running right now, each with a button that turns it
//  off. It keeps itself up to date.
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface LiveTweaksCard : UIView
// NO: nothing is running or being turned off, so there is nothing to show.
@property (nonatomic, readonly) BOOL hasTweaks;
// The rows, and maybe hasTweaks, are different now.
@property (nonatomic, copy, nullable) void (^onChange)(LiveTweaksCard *card);
- (void)refresh;
@end

NS_ASSUME_NONNULL_END
