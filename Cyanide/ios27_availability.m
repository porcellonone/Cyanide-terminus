//
//  ios27_availability.m
//  Cyanide
//

#import "ios27_availability.h"
#import "SettingsViewController.h"
#import "LaraViewController.h"

static NSString * const kLive    = @"Live tweaks aren't available on iOS 27 yet.";
static NSString * const kFiles   = @"Needs file access, which isn't available on iOS 27 yet.";
static NSString * const kProcess = @"Needs access to another system process, which isn't available on iOS 27 yet.";
static NSString * const kAdapt   = @"Not adapted to iOS 27 yet.";

static BOOL ios27_applies(void)
{
    static BOOL applies;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        applies = NSProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27;
    });
    return applies;
}

NSString *ios27_unavailable_key(NSString *enabledKey)
{
    if (!enabledKey || !ios27_applies()) return nil;
    static NSDictionary<NSString *, NSString *> *blocked;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        blocked = @{
            // Everything that keeps the SpringBoard session open or runs a
            // loop (see settings_each_springboard_cleanup_entry).
            kSettingsStatBarEnabled:         kLive,
            kSettingsNSBarEnabled:           kLive,
            kSettingsNiceBarLiteEnabled:     kLive,
            kSettingsAxonLiteEnabled:        kLive,
            kSettingsAppSwitcherGridEnabled: kLive,
            kSettingsGravityLiteEnabled:     kLive,
            kSettingsThemerEnabled:          kLive,
            kSettingsSnowBoardLiteEnabled:   kLive,
            kSettingsLiveWPEnabled:          kLive,
            kSettingsStageStripEnabled:      kLive,
            kSettingsFastLockXLiteEnabled:   kLive,
            kSettingsQuickLoaderEnabled:     kLive,
            kSettingsRepoTweaksEnabled:      kLive,
            kSettingsPowercuffEnabled:          kProcess,   // thermalmonitord
            kSettingsCarPlayWithoutSiriEnabled: kProcess,   // CarPlay
            kSettingsFloatingDockEnabled:    kAdapt,
            kSettingsSBToolsWithTweaks:      kAdapt,
        };
    });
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
        case SectionAppSwitcherGrid: return ios27_unavailable_key(kSettingsAppSwitcherGridEnabled);
        case SectionGravityLite:     return ios27_unavailable_key(kSettingsGravityLiteEnabled);
        case SectionThemer:          return ios27_unavailable_key(kSettingsThemerEnabled);
        case SectionSnowBoardLite:   return ios27_unavailable_key(kSettingsSnowBoardLiteEnabled);
        case SectionLiveWP:          return ios27_unavailable_key(kSettingsLiveWPEnabled);
        case SectionFastLockXLite:   return ios27_unavailable_key(kSettingsFastLockXLiteEnabled);
        case SectionQuickLoader:     return ios27_unavailable_key(kSettingsQuickLoaderEnabled);
        case SectionRepoTweaks:      return ios27_unavailable_key(kSettingsRepoTweaksEnabled);
        case SectionPowercuff:       return ios27_unavailable_key(kSettingsPowercuffEnabled);
        case SectionCarPlay:         return ios27_unavailable_key(kSettingsCarPlayWithoutSiriEnabled);
        case SectionFloatingDock:    return ios27_unavailable_key(kSettingsFloatingDockEnabled);
        // Its Location Services switch works through SpringBoard and stays on
        // in the Control Center button and the Shortcuts action.
        case SectionLocationSim:     return kProcess;
        case SectionOTA:
        case SectionSupervision:
        case SectionNanoRegistry:
        case SectionPasscodeTheme:   return kFiles;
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
            @"reboot":        kAdapt,
            @"procmgr":       kProcess,
            @"daemons":       kProcess,
            @"sysinfo":       kProcess,
            @"filebrowser":   kFiles,
            @"cleaner":       kFiles,
            @"callrecording": kFiles,
            @"homebar":       kFiles,
            @"mobilegestalt": kFiles,
            @"tendies":       kFiles,
            // These list apps or passes from outside Cyanide's sandbox.
            lara(LaraToolJIT):         kFiles,
            lara(LaraToolAppLimit):    kFiles,
            lara(LaraToolCards):       kFiles,
            lara(LaraToolDecrypt):     kFiles,
            lara(LaraToolFonts):       kFiles,
            lara(LaraToolSpringBoard): kAdapt,
        };
    });
    return blocked[tool];
}
