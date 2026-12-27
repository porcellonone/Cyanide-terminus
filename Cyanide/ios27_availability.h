//
//  ios27_availability.h
//  Cyanide
//
//  What can't run on iOS 27 (Terminus) yet. Terminus gives kernel access and a
//  session inside SpringBoard; there is no file access, no launchd session and
//  no session in other system processes, and live tweaks are off. Blocked
//  items stay visible but disabled. To turn one on again, delete its entry in
//  ios27_availability.m. Always nil below iOS 27.
//

#ifndef ios27_availability_h
#define ios27_availability_h

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// Each returns why the item is off, or nil when it may be used.
NSString * _Nullable ios27_unavailable_key(NSString * _Nullable enabledKey);    // kSettings…Enabled
NSString * _Nullable ios27_unavailable_section(NSInteger settingsSection);      // SettingsSection
NSString * _Nullable ios27_unavailable_tool(NSString * _Nullable tool);         // "reboot", "procmgr", "lara.<LaraTool>", …

NS_ASSUME_NONNULL_END

#endif /* ios27_availability_h */
