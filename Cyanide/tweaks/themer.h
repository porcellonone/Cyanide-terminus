//
//  themer.h
//  Icon themes, applied once to the apps' icons in SpringBoard's memory.
//

#ifndef themer_h
#define themer_h

#import <Foundation/Foundation.h>
#import <stdbool.h>

// Hard per-icon byte cap used by both the importer and the apply path.
// Keep these in lockstep: importing a PNG the apply path will refuse makes a
// theme look complete when some icons are silently skipped.
#define THEMER_MAX_ICON_BYTES (1u << 18)   // 256 KB

// Corner radius of iOS 26 and 27's icons, as a part of their width.
#define THEMER_CORNER 0.26

// All of these need the SpringBoard RemoteCall session, under settings_rc_lock.

// Applies the theme in a folder of `<bundleID>.png` files.
bool themer_apply_in_session(const char *themePath);

// Applies a theme of PNG data by bundle identifier. Icons of an earlier theme
// that this one doesn't have get their usual image back.
bool themer_apply_data_in_session(NSDictionary<NSString *, NSData *> *imageDataByBundle);

// Gives all icons their usual image back.
bool themer_restore_stock_in_session(void);

#endif /* themer_h */
