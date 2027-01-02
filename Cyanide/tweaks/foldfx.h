//
//  foldfx.h
//  Cyanide
//
//  Copyright (C) 2026 George Barnes (ossieandco), https://github.com/ossieandco
//  Part of Cyanide, licensed under AGPL-3.0. See LICENSE.
//
//  PlsDontCrack: the icons of an iPhone Duo's home screens move with the hinge while
//  the phone is opened or closed. Applied once; like Cylinder it then runs in
//  SpringBoard by itself, until it is turned off or SpringBoard restarts.
//

#ifndef foldfx_h
#define foldfx_h

#import <Foundation/Foundation.h>
#import <stdbool.h>

// Whether this is a phone that folds.
bool foldfx_supported(void);

NSArray<NSString *> *foldfx_all_effects(void);
NSString *foldfx_effect_about(NSString *effect);

// All need an open SpringBoard session. With `replaceApple` iOS's own effect (blur,
// bend and shadow) is off; otherwise both are seen together.
bool foldfx_apply_in_session(NSString *effect, bool replaceApple);
bool foldfx_stop_in_session(void);
void foldfx_forget_remote_state(void);

#endif /* foldfx_h */
