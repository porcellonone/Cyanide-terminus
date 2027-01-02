//
//  ios27_availability.m
//  Cyanide
//

#import "ios27_availability.h"
#import "SettingsViewController.h"
#import "LaraViewController.h"
#import "kexploit/offsets.h"
#import "kexploit/terminus_duo_selftest.h"
#import "kexploit/terminus_a13_legacy.h"
#import "kexploit/machine_info.h"
#import "tweaks/foldfx.h"
#import "tweaks/force120.h"
#import <sys/sysctl.h>

static NSString * const kRetired = @"No longer part of Cyanide.";
static NSString * const kLive    = @"Live tweaks aren't available on this device yet.";
static NSString * const kProcess = @"Needs access to another system process, which isn't available on iOS 27 yet.";
static NSString * const kProcessA13 = @"Not tested on this device with iOS 27 yet.";
static NSString * const kFolds   = @"Only for the iPhone Duo.";
static NSString * const kSlow    = @"Only for devices with a 120 Hz screen.";

static BOOL ios27_applies(void)
{
    static BOOL applies;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        applies = NSProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27;
    });
    return applies;
}

BOOL ios27_live_tweaks_removed(void)
{
    static BOOL removed;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        uint32_t family = 0;
        size_t size = sizeof(family);
        removed = ios27_applies() &&
                  sysctlbyname("hw.cpufamily", &family, &size, NULL, 0) == 0 &&
                  family == CPUFAMILY_ARM_LIGHTNING_THUNDER;
    });
    return removed;
}

// They only work while Cyanide stays open and connected to SpringBoard. jinsb
// (https://github.com/34306/jinsb) puts such tweaks into SpringBoard instead.
NSArray<NSString *> *ios27_retired_keys(void)
{
    return @[
        kSettingsStatBarEnabled,
        kSettingsNSBarEnabled,
        kSettingsNiceBarLiteEnabled,
        kSettingsAxonLiteEnabled,
        kSettingsGravityLiteEnabled,
        kSettingsStageStripEnabled,
    ];
}

// kRetired is gone everywhere, kFolds on phones that don't fold, kSlow on 60 Hz screens, kLive on A13. Anything else that is off stays listed.
static BOOL ios27_reason_hides(NSString *reason)
{
    return [reason isEqualToString:kRetired] || [reason isEqualToString:kFolds] || [reason isEqualToString:kSlow] || (ios27_live_tweaks_removed() && [reason isEqualToString:kLive]);
}

BOOL ios27_removed_key(NSString *enabledKey)
{
    return ios27_reason_hides(ios27_unavailable_key(enabledKey));
}

BOOL ios27_removed_section(NSInteger settingsSection)
{
    return ios27_reason_hides(ios27_unavailable_section(settingsSection));
}

NSString *ios27_unavailable_key(NSString *enabledKey)
{
    if (!enabledKey || !ios27_applies()) return nil;
    static NSDictionary<NSString *, NSString *> *blocked;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableDictionary<NSString *, NSString *> *map = [NSMutableDictionary dictionary];
        // Live tweaks keep a SpringBoard session open and call into it while
        // Cyanide is minimized. They need the local Duo session to be able to
        // run SpringBoard's main loop in slices between commands. The A13
        // session leaves the main thread alone, but it parks SpringBoard's
        // second thread (usually the Wi-Fi callback thread) for its whole
        // life, doesn't serialize calls from several loops, and its teardown
        // doesn't check that SpringBoard is still the same process. A13, the
        // file-tools-only beta builds, a helper-hosted session and the A15
        // target where a nested run loop doesn't refresh the watchdog keep the
        // old gate.
        if (ios27_live_tweaks_removed() || !TerminusDuoLiveSessionSupported()) {
            for (NSString *key in @[
                kSettingsLiveWPEnabled,
                kSettingsQuickLoaderEnabled,
                kSettingsRepoTweaksEnabled,
            ]) map[key] = kLive;
        }
        for (NSString *key in ios27_retired_keys()) map[key] = kRetired;
        // iOS 27 draws these places with glass, which its recipes don't reach.
        // Clear Backgrounds and Hide Dock Background are there instead.
        map[kSettingsSBToolsWithTweaks] = kRetired;
        if (!foldfx_supported()) map[kSettingsFoldFXEnabled] = kFolds;
        if (!force120_supported()) map[kSettingsForce120Enabled] = kSlow;
        blocked = [map copy];
    });
    // These connect to a process of their own (thermalmonitord, CarPlay).
    if (([enabledKey isEqualToString:kSettingsPowercuffEnabled] ||
         [enabledKey isEqualToString:kSettingsCarPlayWithoutSiriEnabled]) &&
        !TerminusDuoRemoteCallSupported() && !TerminusA13LegacyDevice()) return kProcessA13;
    return blocked[enabledKey];
}

NSString *ios27_unavailable_section(NSInteger settingsSection)
{
    if (!ios27_applies()) return nil;
    switch ((SettingsSection)settingsSection) {
        case SectionStatBar:         return ios27_unavailable_key(kSettingsStatBarEnabled);
        case SectionNSBar:           return ios27_unavailable_key(kSettingsNSBarEnabled);
        case SectionNiceBarLite:     return ios27_unavailable_key(kSettingsNiceBarLiteEnabled);
        case SectionAxonLite:        return ios27_unavailable_key(kSettingsAxonLiteEnabled);
        case SectionGravityLite:     return ios27_unavailable_key(kSettingsGravityLiteEnabled);
        case SectionThemer:          return ios27_unavailable_key(kSettingsThemerEnabled);
        case SectionSnowBoardLite:   return ios27_unavailable_key(kSettingsSnowBoardLiteEnabled);
        case SectionLiveWP:          return ios27_unavailable_key(kSettingsLiveWPEnabled);
        case SectionQuickLoader:     return ios27_unavailable_key(kSettingsQuickLoaderEnabled);
        case SectionRepoTweaks:      return ios27_unavailable_key(kSettingsRepoTweaksEnabled);
        case SectionPowercuff:       return ios27_unavailable_key(kSettingsPowercuffEnabled);
        case SectionFoldFX:          return ios27_unavailable_key(kSettingsFoldFXEnabled);
        case SectionCarPlay:         return ios27_unavailable_key(kSettingsCarPlayWithoutSiriEnabled);
        // Needs a host with com.apple.locationd.simulation: SpringBoard has none
        // on iOS 27. Maps does, but opening it and connecting to it are two
        // connections, and a launch has one.
        // Its Location Services switch works through SpringBoard and stays on
        // in the Control Center button and the Shortcuts action.
        case SectionLocationSim:     return kProcess;
        // OTA, Supervision, and Watch Pairing write data-volume plists through
        // Terminus sandbox tokens (terminus_sbx.m) and APFS chmod/chown.
        case SectionCallRecordingSound: return ios27_unavailable_tool(@"callrecording");
        case SectionHideHomeBar:     return ios27_unavailable_tool(@"homebar");
        case SectionLandscapeLock:   return ios27_unavailable_tool(@"homebar");
        default:                     return nil;
    }
}

NSString *ios27_unavailable_tool(NSString *tool)
{
    if (!tool || !ios27_applies()) return nil;
    static NSDictionary<NSString *, NSString *> *blocked;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *(^lara)(LaraTool) = ^NSString *(LaraTool t) {
            return [NSString stringWithFormat:@"lara.%ld", (long)t];
        };
        blocked = @{
            // The Process Viewer reads no kernel memory; Force Quit's does.
            @"kernelprocmgr": kProcess,
            // Call Recording Sound, MobileGestalt, Daemon Manager, System
            // Cleanup and 3-App Limit use Terminus root tokens / APFS inode
            // writes.
            // App Decrypt uses Terminus kernel reads and a SpringBoard session;
            // it stays blocked only on devices that can't open that session.
            lara(LaraToolSpringBoard): kRetired,
        };
    });
    // Hide Home Bar and App Decrypt need a SpringBoard session. Font Overwrite
    // maps the font's file object writable, as App Decrypt maps an app's to read
    // it, so it runs on the same devices.
    if (([tool isEqualToString:@"homebar"] ||
         [tool isEqualToString:[NSString stringWithFormat:@"lara.%ld", (long)LaraToolFonts]] ||
         [tool isEqualToString:[NSString stringWithFormat:@"lara.%ld", (long)LaraToolDecrypt]]) &&
        !TerminusDuoRemoteCallSupported() && !TerminusA13LegacyDevice()) return kProcessA13;
    return blocked[tool];
}
