//
//  FoldEffectsViewController.h
//  Cyanide
//
//  Copyright (C) 2026 George Barnes (ossieandco), https://github.com/ossieandco
//  Part of Cyanide, licensed under AGPL-3.0. See LICENSE.
//
//  Picks what the home screen does while an iPhone Duo is folded, with a small phone
//  that shows it.
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface FoldEffectsViewController : UITableViewController
- (instancetype)initWithEffect:(nullable NSString *)effect onChange:(void (^)(NSString *effect))onChange;
@end

NS_ASSUME_NONNULL_END
