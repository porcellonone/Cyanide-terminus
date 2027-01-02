//
//  PackageCatalog.m
//  Cyanide
//

#import "PackageCatalog.h"
#import "../SettingsViewController.h"
#import "../ios27_availability.h"
#import "../tweaks/RepoTweaks.h"
#import "../tweaks/experimental_tweaks.h"

@interface Package ()
@property (nonatomic, readwrite, copy) NSString *symbolName;
@property (nonatomic, readwrite, copy) NSString *author;
@end

@implementation PackageCatalog

static NSString *catalog_string_or_empty(id value)
{
    return [value isKindOfClass:NSString.class] ? (NSString *)value : @"";
}

static NSArray<NSString *> *catalog_repotweaks_urls(NSUserDefaults *d)
{
    id raw = [d objectForKey:@"RepoTweaksURLs"];
    if (![raw isKindOfClass:NSArray.class]) return @[];
    NSMutableArray<NSString *> *urls = [NSMutableArray array];
    for (id value in (NSArray *)raw) {
        if ([value isKindOfClass:NSString.class]) [urls addObject:value];
    }
    return urls;
}

static NSDictionary *catalog_repotweaks_caches(NSUserDefaults *d)
{
    id raw = [d objectForKey:@"RepoTweaksCaches"];
    return [raw isKindOfClass:NSDictionary.class] ? (NSDictionary *)raw : @{};
}

static BOOL catalog_repo_script_requires_native_bridge(NSString *rawScript)
{
    if (![rawScript isKindOfClass:NSString.class] || rawScript.length == 0) return NO;
    return [rawScript containsString:@"nativeCallBuff"] ||
           [rawScript containsString:@"runOnMainEvaluate"] ||
           [rawScript containsString:@"Native.callSymbol"];
}

// Why a package can't run on this iOS, or nil.
static NSString *catalog_ios27_reason(Package *pkg)
{
    return ios27_unavailable_key(pkg.enabledKey) ?: ios27_unavailable_section(pkg.settingsSection);
}

+ (NSArray<Package *> *)repoPackages
{
    if (!repotweaks_sources_enabled()) return @[];
    repotweaks_seed_default_repos();

    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSDictionary *caches = catalog_repotweaks_caches(d);
    NSMutableArray<Package *> *packages = [NSMutableArray array];

    for (NSString *url in catalog_repotweaks_urls(d)) {
        id repoRaw = caches[url];
        if (![repoRaw isKindOfClass:NSDictionary.class]) continue;
        NSDictionary *repo = (NSDictionary *)repoRaw;
        NSString *repoName = catalog_string_or_empty(repo[@"repoName"]);
        NSString *author = catalog_string_or_empty(repo[@"author"]);
        id tweaksRaw = repo[@"tweaks"];
        if (![tweaksRaw isKindOfClass:NSArray.class]) continue;

        for (id tweakRaw in (NSArray *)tweaksRaw) {
            if (![tweakRaw isKindOfClass:NSDictionary.class]) continue;
            NSDictionary *tweak = (NSDictionary *)tweakRaw;
            NSString *tweakID = catalog_string_or_empty(tweak[@"id"]);
            NSString *name = catalog_string_or_empty(tweak[@"name"]);
            NSString *scriptURL = catalog_string_or_empty(tweak[@"scriptURL"]);
            if (tweakID.length == 0 || name.length == 0 || scriptURL.length == 0) continue;

            NSString *identifier = [NSString stringWithFormat:@"repo.%@", repotweaks_storage_key(url, tweakID)];
            Package *pkg = [[Package alloc] initRepoTweakWithIdentifier:identifier
                                                                   name:name
                                                       shortDescription:catalog_string_or_empty(tweak[@"description"])
                                                                version:catalog_string_or_empty(tweak[@"version"])
                                                                 author:author
                                                               repoName:repoName
                                                                repoURL:url
                                                            repoTweakID:tweakID
                                                           repoScriptURL:scriptURL];
            NSString *symbol = catalog_string_or_empty(tweak[@"symbol"]);
            if (symbol.length > 0) pkg.symbolName = symbol;
            NSString *tweakAuthor = catalog_string_or_empty(tweak[@"author"]);
            if (tweakAuthor.length > 0) pkg.author = tweakAuthor;
            NSString *rawScript = [d stringForKey:repotweaks_script_defaults_key(url, tweakID)];
            NSString *unsupportedReason = repotweaks_unsupported_reason(tweak) ?:
                ios27_unavailable_key(pkg.repoNativeEnabledKey ?: kSettingsQuickLoaderEnabled);
            if (!unsupportedReason && [pkg.repoNativeEnabledKey isEqualToString:kSettingsPowercuffEnabled])
                unsupportedReason = @"Powercuff is a manual tool now: you find it in Settings.";
            if (unsupportedReason.length > 0) {
                pkg.installDisabledReason = unsupportedReason;
                pkg.unstableWarning = unsupportedReason;
            } else if (rawScript.length == 0) {
                pkg.installDisabledReason = @"Refresh this source from the Sources tab before installing.";
            } else if (pkg.repoTweakUsesQuickLoader && catalog_repo_script_requires_native_bridge(rawScript)) {
                pkg.installDisabledReason = @"This repo tweak needs a dedicated Cyanide native backend before it can install.";
            }
            [packages addObject:pkg];
        }
    }

    return [packages sortedArrayUsingComparator:^NSComparisonResult(Package *a, Package *b) {
        return [a.name caseInsensitiveCompare:b.name];
    }];
}

// Underlying section indices for the detail-mode SettingsViewController push.
// Defined directly from the shared SettingsSection enum (SettingsViewController.h)
// so they track the enum automatically — the previous hand-copied numbers had
// drifted (e.g. kSecLayoutExtras was 15 = SectionSnowBoardLite, so "Customize
// Home Layout Extras" opened the theme selector).
static const NSInteger kSecSBC              = SectionSBC;
static const NSInteger kSecStatBar          = SectionStatBar;
static const NSInteger kSecNSBar            = SectionNSBar;
static const NSInteger kSecNiceBarLite      = SectionNiceBarLite;
static const NSInteger kSecDragCoefficient  = SectionDragCoefficient;
static const NSInteger kSecPageDots         = SectionPageDots;
static const NSInteger kSecDockBackground   = SectionDockBackground;
static const NSInteger kSecIconLayoutBackup = SectionIconLayoutBackup;
static const NSInteger kSecLayoutExtras     = SectionLayoutExtras;
static const NSInteger kSecSnowBoardLite    = SectionSnowBoardLite;
static const NSInteger kSecLiveWP           = SectionLiveWP;
static const NSInteger kSecLocationSim      = SectionLocationSim;
static const NSInteger kSecAppSwitcherGrid  = SectionAppSwitcherGrid;
static const NSInteger kSecFastLockXLite    = SectionFastLockXLite;
static const NSInteger kSecQuickLoader      = SectionQuickLoader;
static const NSInteger kSecRepoTweaks       = SectionRepoTweaks;
static const NSInteger kSecCarPlay          = SectionCarPlay;
static const NSInteger kSecSwitcherAutoClose = SectionSwitcherAutoClose;
static const NSInteger kSecCarrierAlias     = SectionCarrierAlias;
static const NSInteger kSecCylinder         = SectionCylinder;
static const NSInteger kSecCircleIcons      = SectionCircleIcons;
static const NSInteger kSecForce120         = SectionForce120;
static const NSInteger kSecClearBackgrounds = SectionClearBackgrounds;
static const NSInteger kSecFloatingDock     = SectionFloatingDock;
static const NSInteger kSecFoldFX           = SectionFoldFX;

+ (NSArray<Package *> *)allPackages
{
    NSArray<Package *> *full = [self allPackagesIncludingExperimental];
    BOOL experimentalOn = [[NSUserDefaults standardUserDefaults]
                            boolForKey:kSettingsExperimentalTweaksEnabled];

    NSMutableArray<Package *> *out = [NSMutableArray arrayWithCapacity:full.count];
    for (Package *p in full) {
        if (p.creatorOnly) continue;
        if (p.experimental && !experimentalOn) continue;
        if (ios27_removed_key(p.enabledKey) || ios27_removed_section(p.settingsSection)) continue;
        [out addObject:p];
    }
    return out;
}

+ (NSArray<Package *> *)allPackagesIncludingExperimental
{
    static NSArray<Package *> *list;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *version = @"1.0";
        Package *statBar = [[Package alloc] initWithIdentifier:@"com.cyanide.statbar"
                                           name:@"StatBar"
                               shortDescription:@"Battery temperature + free RAM overlay"
                                longDescription:@"Installs an overlay window in SpringBoard that shows live battery temperature and free RAM next to the system status bar. Refresh timing is adjustable so you can trade live updates for battery life.\n\nConfigure units, visible metrics, and refresh speed in the Settings tab."
                                        version:version
                                         author:@"zeroxjf"
                                       category:@"Status Bar"
                                     symbolName:@"thermometer.medium"
                                           kind:PackageInstallKindToggle
                                     enabledKey:kSettingsStatBarEnabled
                                          isNew:NO];
        statBar.settingsSection = kSecStatBar;

        Package *nsBar = [[Package alloc] initWithIdentifier:@"com.cyanide.nsbar"
                                           name:@"NSBar"
                               shortDescription:@"Network speed overlay in the status bar"
                                longDescription:@"Displays real-time download and upload speed in a compact SpringBoard status-bar overlay. Pick its corner or center position in Settings.\n\nPorted from d1y/cyanide-ios."
                                        version:version
                                         author:@"d1y"
                                       category:@"Status Bar"
                                     symbolName:@"network"
                                           kind:PackageInstallKindToggle
                                     enabledKey:kSettingsNSBarEnabled
                                          isNew:NO];
        nsBar.settingsSection = kSecNSBar;

        Package *niceBarLite = [[Package alloc] initWithIdentifier:@"com.cyanide.nicebarlite"
                                           name:@"NiceBar Lite"
                               shortDescription:@"NiceBar-style status labels"
                                longDescription:@"Adds configurable text labels around the status bar. Slots can show custom text, date/time formats, and system values such as battery, memory, network speed, uptime, IP address, disk space, thermal state, and traffic counters.\n\nPorted from d1y/cyanide-ios."
                                        version:version
                                         author:@"d1y"
                                       category:@"Status Bar"
                                     symbolName:@"textformat.size"
                                           kind:PackageInstallKindToggle
                                     enabledKey:kSettingsNiceBarLiteEnabled
                                          isNew:NO];
        niceBarLite.settingsSection = kSecNiceBarLite;

#if CYANIDE_EXPERIMENTAL_TWEAKS_AVAILABLE
#endif

        Package *sbc = [[Package alloc] initWithIdentifier:@"com.cyanide.sbcustomizer"
                                           name:@"SBCustomizer"
                               shortDescription:@"Custom dock, grid, and app placement"
                                longDescription:@"Customizes the dock icon count and the home screen icon grid (columns and rows; on iPad also separately for landscape). It can move a selected app into a newly available Dock slot and optionally hide icon labels. To bring icons back to their places after a respring, use Icon Layout Backup.\n\nThe Watusi WhatsApp duplicate is selected by default for the optional Dock move; enter another app's bundle identifier in Settings to change it."
                                        version:@"1.1"
                                         author:@"zeroxjf / Kolbicz"
                                       category:@"Home Screen"
                                     symbolName:@"square.grid.3x3.fill"
                                           kind:PackageInstallKindToggle
                                     enabledKey:kSettingsSBCEnabled
                                          isNew:NO];
        sbc.settingsSection = kSecSBC;

        // Manual tool (DirectTool), like OTA Updates: nothing to install or
        // keep applied. The CarPlay process only exists once a car connected, so
        // the lift is a one-time action at that moment.
        Package *carPlayWithoutSiri = [[Package alloc] initWithIdentifier:@"com.cyanide.carplay-without-siri"
                                           name:@"CarPlay without Siri"
                               shortDescription:@"Use CarPlay while Siri is turned off"
                                longDescription:@"Since iOS 18, CarPlay shows \"CarPlay Not Available — To use CarPlay, enable Siri\" while Siri is off. That screen is drawn by the iPhone itself; this lifts it, and Siri stays off.\n\nThis is a manual tool, not a queued package. Do it while the car is connected: tap Lift CarPlay Lock-out under Open Controls, use the \"CarPlay\" Control Center button, the \"CarPlay without Siri\" Shortcuts action (e.g. in a \"When CarPlay connects\" automation, set to run immediately), or a cyanide://carplay link. It needs kernel access from an earlier Run; without a car connected it does nothing.\n\nCarPlay is then kept running after you disconnect, so the next connections should work too, until the device restarts. This part is new and not tested in a car yet. If the message comes back, do it again.\n\nThe car's voice button does nothing while Siri is off. Not tested in many cars yet: if it doesn't work, send the Log right after applying."
                                        version:version
                                         author:@"kolbicz"
                                       category:@"System"
                                     symbolName:@"car.fill"
                                           kind:PackageInstallKindDirectTool
                                     enabledKey:nil
                                          isNew:YES];
        carPlayWithoutSiri.settingsSection = kSecCarPlay;

        Package *axon = [[Package alloc] initWithIdentifier:@"com.cyanide.axonlite"
                                           name:@"Axon Lite"
                               shortDescription:@"Group Notification Center requests by app"
                                longDescription:@"Groups visible Notification Center requests by app in a SpringBoard overlay and filters duplicates while Cyanide keeps the RemoteCall session alive.\n\nNo extra configuration."
                                        version:version
                                         author:@"zeroxjf"
                                       category:@"SpringBoard"
                                     symbolName:@"bell.badge.fill"
                                           kind:PackageInstallKindToggle
                                     enabledKey:kSettingsAxonLiteEnabled
                                          isNew:NO];
        axon.unstableWarning = @"Experimental: work-in-progress. Expect SpringBoard crashes, dropped notifications, layout glitches, and breakage between Cyanide builds. Don't rely on it for anything important.";

#if CYANIDE_EXPERIMENTAL_TWEAKS_AVAILABLE


        Package *stageStrip = [[Package alloc] initWithIdentifier:@"com.cyanide.stagestrip"
                                           name:@"Dynamic Stage Lite"
                               shortDescription:@"Two floating app windows, iPad-style"
                                longDescription:
            @"Run two apps as floating, resizable windows on top of SpringBoard.\n\n"
            @"Based on Dynamic Stage by tomt000 — the original Stage Manager-for-iPhone tweak. Dynamic Stage Lite is an independent, RemoteCall-only re-implementation of the split-view + scene-hosting design; no original tweak code or assets are reused. Go check out tomt000's full version on Havoc.\n\n"
            @"How to use:\n"
            @"• Tap the dot in the bottom-right corner of the screen to open the picker.\n"
            @"• Tap two apps to launch them side-by-side.\n"
            @"• Drag the top bar to move; drag any corner to resize.\n"
            @"• X in the top-left of a window closes it.\n"
            @"• Gear in the picker tray jumps back to Cyanide settings.\n\n"
            @"First Run is slow. The picker has to enumerate every installed app over RemoteCall and build a tile per app — expect 1-2 minutes on a fresh install. Re-Runs reuse the cache and are fast.\n\n"
            @"Rough edges:\n"
            @"• Touch routing into hosted apps isn't wired — windows are for viewing/switching, not scrolling or typing.\n"
            @"• Auto-close on full-screen launch is not yet hooked up; close manually with the X.\n"
            @"• Gestures may stutter while the App Library is still filling in."
                                        version:version
                                         author:@"zeroxjf"
                                       category:@"Beta"
                                     symbolName:@"sidebar.left"
                                           kind:PackageInstallKindToggle
                                     enabledKey:kSettingsStageStripEnabled
                                          isNew:NO];
        stageStrip.unstableWarning = @"Beta / unstable: First Run takes 1-2 minutes because the picker enumerates every installed app and builds a tile per app. Re-Runs are fast. Touch routing into hosted windows isn't wired yet, so scrolling/typing inside a floating window may not work.";
#endif

        Package *locationSim = [[Package alloc] initWithIdentifier:@"com.cyanide.locationsim"
                                           name:@"Location Simulator"
                               shortDescription:@"CoreLocation static point simulation"
                                longDescription:@"Spoofs the device's GPS location via Apple's CLSimulationManager. Requires Apple Maps installed and set up — Maps is the RemoteCall host process that drives the simulation.\n\nThis is a manual tool, not an installable package. Open Controls, choose a target, then use Simulate Current Target or Restore Real Location. Each run opens the activity log and marks completion when the request returns. Reset may take a few minutes and may require a reboot plus extra wait time.\n\nSettings exposes the current target plus altitude and accuracy. v1 is static-point only; route playback and alternate daemon hosts are next.\n\nNot all apps respect the simulated location. Apps that use their own location validation or additional signals may ignore it.\n\nCredits: kolbicz provided the GPS spoofer RemoteCall/CLSimulationManager prototype this is based on. ezzuldinSt's LSpoof provided the app-side CLLocationManager spoofing, picker, bookmarks, and route-simulation reference.\n\nSystem-behavior warning: simulated locations can affect more than maps. Features tied to location, including time zone, date/time behavior, weather, automation, reminders, and service checks, may behave unexpectedly. Only use this if you know what you're doing.\n\nLegal and service-use note: simulated locations may violate app terms, platform rules, game rules, ride-share or delivery policies, or local law depending on how they are used. Use only where you have permission. You are responsible for your use and apply or restore this tweak at your own risk."
                                        version:version
                                         author:@"zeroxjf, kolbicz, ezzuldinSt"
                                       category:@"System"
                                     symbolName:@"location.fill"
                                           kind:PackageInstallKindDirectTool
                                     enabledKey:nil
                                          isNew:NO];
        locationSim.settingsSection = kSecLocationSim;
        locationSim.experimental = NO;
        locationSim.unstableWarning = @"Beta: requires Apple Maps installed and set up. Changes CoreLocation's active simulation state — may affect time zone, date/time, and other location-tied behavior. Some apps and services prohibit or detect simulated locations. Only use this if you know what you're doing.";

        Package *snowboardLite = [[Package alloc] initWithIdentifier:@"com.cyanide.snowboardlite"
                                           name:@"SnowBoard Lite"
                               shortDescription:@"Local SnowBoard-style icon themes"
                                longDescription:@"Gives your apps the icons of a SnowBoard/IconBundles theme on all home screen pages, in the Dock, in folders and in the App Library. Comes with an iOS 6 theme and imports your own.\n\nIt is a single change: nothing keeps running afterwards. To theme apps you install later, re-apply your tweaks with the arrow at the top of Packages. Clock's hands don't move while it is themed. Search, Settings and notifications keep the usual icons.\n\nApplied in memory: a respring undoes it until the next Cyanide run.\n\nPorted from d1y/cyanide-ios."
                                        version:version
                                         author:@"d1y"
                                       category:@"Theming"
                                     symbolName:@"square.stack.3d.up.fill"
                                          kind:PackageInstallKindToggle
                                     enabledKey:kSettingsSnowBoardLiteEnabled
                                          isNew:NO];
        snowboardLite.settingsSection = kSecSnowBoardLite;
        snowboardLite.unstableWarning = @"Preview: import or select a SnowBoard Lite theme before applying.";

        Package *liveWP = [[Package alloc] initWithIdentifier:@"com.cyanide.livewp"
                                           name:@"LiveWP"
                               shortDescription:@"Video wallpaper for Home and Lock Screen"
                                longDescription:@"Plays a selected MP4/MOV/M4V video behind SpringBoard's home and lock screen windows while Cyanide keeps the RemoteCall session alive.\n\nPorted from d1y/cyanide-ios."
                                        version:version
                                         author:@"d1y"
                                       category:@"Theming"
                                     symbolName:@"play.rectangle.fill"
                                           kind:PackageInstallKindToggle
                                     enabledKey:kSettingsLiveWPEnabled
                                          isNew:NO];
        liveWP.settingsSection = kSecLiveWP;

        Package *layoutExtras = [[Package alloc] initWithIdentifier:@"com.cyanide.layoutextras"
                                           name:@"Home Layout Extras"
                               shortDescription:@"Extra home/dock padding and per-icon scaling"
                                longDescription:@"Adds extra padding around the home grid and the dock, and scales icons up or down. Stacks on top of SBCustomizer.\n\nDial in left/right/top/bottom padding for the home screen, horizontal padding for the dock, and home/dock icon scale in the Settings tab. Defaults match stock (zero padding, 100% scale).\n\nApplied at Run; not persisted across respring.\n\niOS 18: mutates the SBIconController layout configuration directly (upstream kolbicz path).\niOS 26: walks the live SBIconListView/SBIconView hierarchy and adjusts frames + iconImageInfo per icon (the iOS 26 layout class is read-only). One-shot at Run on iOS 26 — rotation/page swipe may force iOS 26's auto-layout to re-fit, so re-Run if that happens."
                                        version:version
                                         author:@"kolbicz"
                                      category:@"Home Screen"
                                     symbolName:@"square.dashed.inset.filled"
                                           kind:PackageInstallKindToggle
                                     enabledKey:kSettingsLayoutExtrasEnabled
                                          isNew:NO];
        layoutExtras.settingsSection = kSecLayoutExtras;
        NSInteger iosMajor = [[NSProcessInfo processInfo] operatingSystemVersion].majorVersion;
        if (iosMajor >= 26) {
            layoutExtras.knownIssues = @[
                @"iOS 26: layout may reset after rotation or page swipe. Re-run to reapply.",
            ];
        }

        Package *appSwitcherGrid = [[Package alloc] initWithIdentifier:@"com.cyanide.appswitchergrid"
                                           name:@"App Switcher Grid"
                               shortDescription:@"Grid-style app switcher"
                                longDescription:@"Applies a runtime SpringBoard method patch that makes the app switcher use grid/deck style.\n\nThis does not write system files. A respring restores the stock app switcher. If you respring after Hide Home Bar, run App Switcher Grid again because respring resets this live SpringBoard patch.\n\nPorted from d1y/cyanide-ios."
                                        version:version
                                         author:@"rooootdev"
                                       category:@"SpringBoard"
                                     symbolName:@"square.grid.2x2.fill"
                                           kind:PackageInstallKindToggle
                                     enabledKey:kSettingsAppSwitcherGridEnabled
                                          isNew:NO];
        appSwitcherGrid.settingsSection = kSecAppSwitcherGrid;
        appSwitcherGrid.unstableWarning = @"Beta: patches SpringBoard runtime methods in memory. Respring restores stock, but unsupported builds may glitch the app switcher or crash SpringBoard. Re-run after any respring.";

        Package *floatingDock = [[Package alloc] initWithIdentifier:@"com.cyanide.floatingdock"
                                           name:@"iPad Dock"
                               shortDescription:@"iPad-style Dock with App Library"
                                longDescription:@"Turns the Dock into SpringBoard's own iPad-style Dock, including the App Library button, for the current SpringBoard session.\n\nIn its options you can choose how many recent apps it shows, from 1 to 8, turn off the recent apps or the App Library button, and set how far the Dock is from the bottom of the screen.\n\nWrites no system files. Turning it off brings the stock Dock back; so does a respring. Works together with Disable App Library: the App Library is then only in the Dock.\n\nPorted from hxhlb/cyanide."
                                        version:version
                                         author:@"Banana"
                                       category:@"SpringBoard"
                                     symbolName:@"dock.rectangle"
                                           kind:PackageInstallKindToggle
                                     enabledKey:kSettingsFloatingDockEnabled
                                          isNew:YES];
        floatingDock.settingsSection = kSecFloatingDock;
        floatingDock.unstableWarning = @"Uses SpringBoard's private Dock controllers in memory. If the Dock looks wrong, turn it off or respring.";

        Package *lockedPreviews = [[Package alloc] initWithIdentifier:@"com.cyanide.locked-previews"
                                           name:@"Locked App Previews"
                               shortDescription:@"Notification previews for Face ID-locked apps"
                                longDescription:@"Apps locked with \"Require Face ID\" (iOS 18) show their notifications without content, whatever the preview setting says. This lets the normal preview setting apply to them again: Always, When Unlocked or Never, per app or globally. Opening a locked app still asks for Face ID.\n\nThe restored setting is saved by iOS and stays after a respring. Turning this off hides the previews of locked apps again. iOS 18 and later."
                                        version:version
                                         author:@"kolbicz"
                                       category:@"SpringBoard"
                                     symbolName:@"lock.rectangle.stack"
                                           kind:PackageInstallKindToggle
                                     enabledKey:kSettingsLockedPreviewsEnabled
                                          isNew:YES];

        Package *autoClose = [[Package alloc] initWithIdentifier:@"com.cyanide.switcher-autoclose"
                                           name:@"Auto-Close Switcher Cards"
                               shortDescription:@"Remove an app's switcher card when it quits"
                                longDescription:@"When one of the apps you choose quits, SpringBoard removes its App Switcher card, as if you had swiped it away. It works for any app: the card goes as soon as the app's process ends, whether it quits on its own, crashes or is closed by iOS. Apps that are only in the background keep their card.\n\nUseful for apps that open another app and quit, for example a push receiver that opens a chat, which otherwise leave an empty card behind after every use.\n\nChoose the apps in the tweak's settings. Applied in memory: a respring undoes it until the next Cyanide run."
                                        version:version
                                         author:@"kolbicz"
                                       category:@"SpringBoard"
                                     symbolName:@"rectangle.stack.badge.minus"
                                           kind:PackageInstallKindToggle
                                     enabledKey:kSettingsSwitcherAutoCloseEnabled
                                          isNew:YES];
        autoClose.settingsSection = kSecSwitcherAutoClose;

        Package *carrierAlias = [[Package alloc] initWithIdentifier:@"com.cyanide.carrier-alias"
                                           name:@"Carrier Alias"
                               shortDescription:@"Your own names for your carriers"
                                longDescription:@"Shows any name you like in place of your carrier's, wherever SpringBoard shows it. Works with one or two lines.\n\nA name follows the carrier itself, not the SIM slot, so it stays right when eSIMs trade places. Only the label changes: carrier selection, signal and service are untouched.\n\nSet the names in the tweak's settings. The first run finds your carriers, or type a carrier's name as the status bar shows it. Keep Cyanide open and the screen on until the run finishes. Applied in memory: a respring undoes it until the next Cyanide run."
                                        version:@"1.0"
                                         author:@"vishalvinjapuri"
                                       category:@"SpringBoard"
                                     symbolName:@"simcard.2"
                                           kind:PackageInstallKindToggle
                                     enabledKey:kSettingsCarrierAliasEnabled
                                          isNew:YES];

        carrierAlias.settingsSection = kSecCarrierAlias;

        Package *cylinder = [[Package alloc] initWithIdentifier:@"com.cyanide.cylinder"
                                           name:@"Cylinder"
                               shortDescription:@"3D effects when you swipe between pages"
                                longDescription:@"The home screen's pages turn, bend or fly apart as you swipe, and follow your finger both ways. All 62 of Cylinder's effects are here, from Cube to Rubik's Cube, Vortex and Hyperspace, and nine more. See each one before you apply it, or combine several.\n\nThe effect is worked out once for your own icons and then played by SpringBoard itself, so it uses nothing while the home screen is still. New icons and pages get it too.\n\nKeep Cyanide open and the screen on until the run finishes. Applied in memory: a respring undoes it until the next Cyanide run.\n\nThe effects are from Cylinder by Reed Weichler and Ryan Nair (MIT License), by the authors named in the list. Baking the effects and playing them inside SpringBoard is adapted from ossieandco's Cylinder Live (lara-f2), who also made the effects work on both screens of the iPhone Duo."
                                        version:@"1.0"
                                         author:@"vishalvinjapuri"
                                       category:@"SpringBoard"
                                     symbolName:@"cube.transparent"
                                           kind:PackageInstallKindToggle
                                     enabledKey:kSettingsCylinderEnabled
                                          isNew:YES];
        cylinder.settingsSection = kSecCylinder;

        Package *circleIcons = [[Package alloc] initWithIdentifier:@"com.cyanide.circleicons"
                                           name:@"Circle Icons"
                               shortDescription:@"Round icons, where you want them"
                                longDescription:@"Makes app and folder icons round, or just rounder than usual: choose how much in the tweak's settings, and where: on the home screen, in the Dock, in open folders and in the App Library. The Dock includes the iPad Dock with its recent apps. Works with SnowBoard Lite themes and Cylinder.\n\nIt is a single change: nothing keeps running afterwards. Icons that appear later are round as well. Widgets, search and the small icons on closed folders and in App Library groups don't change.\n\nApplied in memory: a respring undoes it until the next Cyanide run."
                                        version:@"1.0"
                                         author:@"kolbicz"
                                       category:@"SpringBoard"
                                     symbolName:@"circle.grid.3x3.fill"
                                           kind:PackageInstallKindToggle
                                     enabledKey:kSettingsCircleIconsEnabled
                                          isNew:YES];
        circleIcons.settingsSection = kSecCircleIcons;

        Package *ccToggles = [[Package alloc] initWithIdentifier:@"com.cyanide.cc-toggles"
                                           name:@"CC Toggles"
                               shortDescription:@"Location, respring and reboot in Control Center, without opening Cyanide"
                                longDescription:@"Three Control Center buttons that work right away. Cyanide isn't opened and can be closed: SpringBoard is set up once to do it when a button asks. Nothing runs in between.\n\n• CC Location Toggle turns Location Services on or off for all apps, like the switch in Settings.\n• CC Respring restarts SpringBoard.\n• CC Reboot restarts the device.\n\nRun Cyanide once, then hold an empty spot in Control Center, tap Add a Control and choose the buttons you want under Cyanide. Respring and reboot don't ask first. The older buttons that opened Cyanide are gone; their Shortcuts actions still work.\n\nApplied in memory: after a respring or restart, also one from these buttons, they do nothing until the next Cyanide run. Another app that knows the signals could use them too, but no app gets access to your location that way."
                                        version:@"1.0"
                                         author:@"kolbicz"
                                       category:@"SpringBoard"
                                     symbolName:@"switch.2"
                                           kind:PackageInstallKindToggle
                                     enabledKey:kSettingsCCTogglesEnabled
                                          isNew:YES];

        Package *clearBackgrounds = [[Package alloc] initWithIdentifier:@"com.cyanide.clear-backgrounds"
                                           name:@"Clear Backgrounds"
                               shortDescription:@"Folders without their glass, closed and open"
                                longDescription:@"Removes the Liquid Glass behind folders, so their apps sit directly on the wallpaper. Choose in the tweak's settings where: closed folders, open folders or both. For the Dock there is Hide Dock Background.\n\nIt is a single change: nothing keeps running and Cyanide can be closed. Folders that appear later have no background either. It doesn't turn Liquid Glass off anywhere else.\n\nApplied in memory: a respring undoes it until the next Cyanide run."
                                        version:@"1.0"
                                         author:@"kolbicz"
                                       category:@"SpringBoard"
                                     symbolName:@"folder"
                                           kind:PackageInstallKindToggle
                                     enabledKey:kSettingsClearBackgroundsEnabled
                                          isNew:YES];
        clearBackgrounds.settingsSection = kSecClearBackgrounds;

        Package *force120 = [[Package alloc] initWithIdentifier:@"com.cyanide.force120"
                                           name:@"Force 120 Hz"
                               shortDescription:@"Smooth scrolling and animations all the time, in apps and on the Home Screen"
                                longDescription:@"iPhones with a 120 Hz screen often scroll at 80 or 60 Hz to save battery. This asks for 120 Hz whenever something moves, at any speed. When nothing moves, the screen can still slow down.\n\nChoose in the tweak's settings where: in apps (on at first) and on the Home Screen (off at first). Apps get it when they open, so close the ones that are open once.\n\nIt is a single change: nothing keeps running and Cyanide can be closed. It uses more battery; how much hasn't been measured. iOS can still choose a lower rate, for example in Low Power Mode or when the iPhone is hot.\n\nApplied in memory: a respring undoes it until the next Cyanide run. Based on work by elixss and SamZong233."
                                        version:@"1.0"
                                         author:@"kolbicz"
                                       category:@"SpringBoard"
                                     symbolName:@"speedometer"
                                           kind:PackageInstallKindToggle
                                     enabledKey:kSettingsForce120Enabled
                                          isNew:YES];
        force120.settingsSection = kSecForce120;

        Package *foldFX = [[Package alloc] initWithIdentifier:@"com.cyanide.plsdontcrack"
                                           name:@"PlsDontCrack"
                               shortDescription:@"Icons that move as you fold the iPhone Duo"
                                longDescription:@"The icons on your home screens follow the hinge while you fold or open the phone: lift off like wings, crease like origami, slip into the fold or are dealt out like cards. Eight effects, made for folding. See each one before you apply it.\n\nThey can replace iOS's own fold effect, or be seen together with it. When the phone rests half open every icon goes back to its place.\n\nSpringBoard plays the effect itself, and only while the hinge moves. Keep Cyanide open and the screen on until the run finishes. Applied in memory: a respring undoes it until the next Cyanide run.\n\nPlsDontCrack and its effects are by ossieandco."
                                        version:@"1.0"
                                         author:@"ossieandco"
                                       category:@"SpringBoard"
                                     symbolName:@"book"
                                           kind:PackageInstallKindToggle
                                     enabledKey:kSettingsFoldFXEnabled
                                          isNew:YES];
        foldFX.settingsSection = kSecFoldFX;

        Package *iconLayoutBackup = [[Package alloc] initWithIdentifier:@"com.cyanide.icon-layout-backup"
                                           name:@"Icon Layout Backup"
                               shortDescription:@"Bring your icons back after a respring or restart"
                                longDescription:@"Saves where your icons are: home screen pages, folders, widgets and the Dock. After one Cyanide run it saves again each time you open an app or lock the device, even with Cyanide closed.\n\nIf your icons have moved after a respring or restart, run Cyanide before you apply anything else. It asks whether to restore the saved layout or keep the current one. The layout from before a restore is kept too, so you can go back to it.\n\nSaving stops with a respring or restart and starts again with the next Cyanide run."
                                        version:@"1.0"
                                         author:@"kolbicz"
                                       category:@"SpringBoard"
                                     symbolName:@"square.grid.3x3.square"
                                           kind:PackageInstallKindToggle
                                     enabledKey:kSettingsIconLayoutBackupEnabled
                                          isNew:YES];
        iconLayoutBackup.settingsSection = kSecIconLayoutBackup;

        Package *quickLoader = [[Package alloc] initWithIdentifier:@"com.cyanide.quickloader"
                                           name:@"QuickLoader"
                               shortDescription:@"Executes custom .js code"
                                longDescription:@"Select a local JavaScript file from Files, configure any declared parameters, and run it through Cyanide's SpringBoard RemoteCall bridge.\n\nOnly run scripts you trust. JavaScript tweaks can send private SpringBoard messages and destabilize the device if the script is buggy."
                                        version:@"1.0"
                                         author:@"Iggy05"
                                       category:@"SpringBoard"
                                     symbolName:@"bolt.fill"
                                           kind:PackageInstallKindToggle
                                     enabledKey:kSettingsQuickLoaderEnabled
                                          isNew:NO];
        quickLoader.settingsSection = kSecQuickLoader;
        quickLoader.unstableWarning = @"Runs user-selected JavaScript with access to Cyanide's RemoteCall helpers. Only use scripts you trust; bad scripts can crash SpringBoard.";

#if CYANIDE_EXPERIMENTAL_TWEAKS_AVAILABLE
        Package *fastLockXLite = [[Package alloc] initWithIdentifier:@"com.cyanide.fastlockx-lite"
                                           name:@"FastLockX Lite"
                               shortDescription:@"Face ID retry + unlock controls"
                                longDescription:@"RemoteCall-only port of the usable FastLockX primitives recovered from the iOS 15 tweak by Artem Kasper.\n\nCredits: original FastLockX by Artem Kasper; Cyanide FastLockX Lite port by zeroxjf.\n\nIt can pulse SpringBoard's biometric retry path, ask the iOS 26 biometric coordinator to start a Mesa/Face ID unlock, and send the original Lock Screen unlock request as a fallback. Installing it through Apply Tweaks keeps those retry/unlock requests armed with SpringBoard timers so pickup-to-unlock can work after Cyanide closes. The pulse loop pauses again after unlock.\n\nUse Disable, Clean Up, or a respring to stop the timers."
                                        version:version
                                         author:@"Artem Kasper / zeroxjf"
                                       category:@"Beta"
                                     symbolName:@"lock.open.fill"
                                           kind:PackageInstallKindToggle
                                     enabledKey:kSettingsFastLockXLiteEnabled
                                          isNew:NO];
        fastLockXLite.settingsSection = kSecFastLockXLite;
        fastLockXLite.unstableWarning = @"Beta / unstable: sends private SpringBoard lock-screen and biometric-resource messages. Always On runs SpringBoard timers while the device is locked, so disable it or respring if Face ID feels noisy or unstable.";
#endif

        Package *disableAppLibrary = [[Package alloc] initWithIdentifier:@"com.cyanide.disable-app-library"
                                           name:@"Disable App Library"
                               shortDescription:@"Remove the App Library page"
                                longDescription:@"Removes the App Library page that sits past your last home-screen page. Swiping past the last page becomes a no-op.\n\nWorks on iOS 17 and later."
                                        version:@"1.1"
                                         author:@"kolbicz"
                                       category:@"SpringBoard"
                                     symbolName:@"square.grid.2x2.fill"
                                           kind:PackageInstallKindToggle
                                     enabledKey:kSettingsDSDisableAppLibrary
                                          isNew:NO];

        // One-shot tweaks are not packages: they write a file or setting once and
        // have nothing to keep applied, so they live only in Settings › One-Time Changes
        // (Lock Screen Timeout, Automation Banners, Passcode Style, OTA Updates,
        // Watch Pairing, Call Recording Sound, Hide Home Bar).
        list = @[
            statBar,
            nsBar,
            niceBarLite,
            sbc,
            layoutExtras,

            disableAppLibrary,

            [[Package alloc] initWithIdentifier:@"com.cyanide.disable-today-view"
                                           name:@"Disable Today View"
                               shortDescription:@"Remove the widgets page on the left"
                                longDescription:@"Removes the page with widgets to the left of your first Home Screen page, so swiping right there does nothing. Your widgets are kept, and so are those on the Home Screen itself. The widgets page of the Lock Screen stays. Turn it off to bring the page back; a respring also does."
                                        version:version
                                         author:@"LoveRecompWithAI"
                                       category:@"SpringBoard"
                                     symbolName:@"sidebar.left"
                                           kind:PackageInstallKindToggle
                                     enabledKey:kSettingsDSDisableTodayView
                                          isNew:YES],

            ({
                Package *spotlight = [[Package alloc] initWithIdentifier:@"com.cyanide.no-spotlight-return"
                                                                    name:@"Spotlight Dismiss"
                                                        shortDescription:@"Go home from a search result, not back to the search"
                                                         longDescription:@"When you open something from Spotlight and go home within a few seconds, iOS shows the search again. With this tweak you land on the Home Screen instead. What you typed stays in the search field. Turn it off to get the old behavior back; a respring also does."
                                                                 version:version
                                                                  author:@"kolbicz"
                                                                category:@"SpringBoard"
                                                              symbolName:@"magnifyingglass"
                                                                    kind:PackageInstallKindToggle
                                                              enabledKey:kSettingsDSNoSpotlightReturn
                                                                   isNew:YES];
                if (UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad)
                    spotlight.installDisabledReason = @"iPads never return to Spotlight, so there is nothing to change here.";
                spotlight;
            }),

            [[Package alloc] initWithIdentifier:@"com.cyanide.disable-icon-flyin"
                                           name:@"Disable Icon Fly-In"
                               shortDescription:@"Skip the icon spring animation"
                                longDescription:@"Skips the spring animation that plays when home screen icons appear after unlock or app switch. Icons just appear in their final position."
                                        version:version
                                         author:@"kolbicz"
                                       category:@"SpringBoard"
                                     symbolName:@"sparkles"
                                           kind:PackageInstallKindToggle
                                     enabledKey:kSettingsDSDisableIconFlyIn
                                          isNew:NO],

            [[Package alloc] initWithIdentifier:@"com.lara.springboard-tools"
                                           name:@"SpringBoard Tools"
                               shortDescription:@"Your dock, folder and Control Center look"
                                longDescription:@"Applies the look set in Settings → Lara → SpringBoard Tools (dock, folders, Control Center, notifications, app switcher) together with the other tweaks, so it comes back with Apply Tweaks after a respring."
                                        version:version
                                         author:@"kolbicz"
                                       category:@"SpringBoard"
                                     symbolName:@"dock.rectangle"
                                           kind:PackageInstallKindToggle
                                     enabledKey:kSettingsSBToolsWithTweaks
                                          isNew:YES],

            [[Package alloc] initWithIdentifier:@"com.cyanide.hide-new-app-dots"
                                           name:@"Hide New App Dots"
                               shortDescription:@"No blue dot next to new or updated apps"
                                longDescription:@"Removes the blue dot iOS shows next to the names of newly installed and recently updated apps, and keeps new ones from appearing until the next respring."
                                        version:version
                                         author:@"kolbicz"
                                       category:@"SpringBoard"
                                     symbolName:@"circle.slash"
                                           kind:PackageInstallKindToggle
                                     enabledKey:kSettingsDSHideNewAppDots
                                          isNew:YES],

            ({
                Package *dockBackground = [[Package alloc] initWithIdentifier:@"com.cyanide.hide-dock-background"
                                           name:@"Hide Dock Background"
                               shortDescription:@"No glass behind the Dock icons, or a color of your own"
                                longDescription:@"Hides the bar behind the Dock icons, so they sit directly on the wallpaper. Or choose a color for it in the tweak's settings, solid or see-through. The icons and their layout stay as they are. Turn it off to bring the glass back; a respring also does."
                                        version:version
                                         author:@"kolbicz"
                                       category:@"SpringBoard"
                                     symbolName:@"dock.rectangle"
                                           kind:PackageInstallKindToggle
                                     enabledKey:kSettingsDSHideDockBackground
                                          isNew:YES];
                dockBackground.settingsSection = kSecDockBackground;
                dockBackground;
            }),

            ({
                Package *pageDots = [[Package alloc] initWithIdentifier:@"com.cyanide.hide-page-dots"
                                           name:@"Hide Page Dots"
                               shortDescription:@"No page dots on the Home Screen"
                                longDescription:@"Hides the row of dots above the Dock that shows which Home Screen page you are on. The Search button, if you use it, stays. Tapping or swiping where the dots were still works, for example to move quickly through your pages. Dots inside folders stay. An option in its settings keeps the empty slider on screen, so you can see where it is. Turn it off to bring the dots back; a respring also does."
                                        version:version
                                         author:@"kolbicz"
                                       category:@"SpringBoard"
                                     symbolName:@"ellipsis"
                                           kind:PackageInstallKindToggle
                                     enabledKey:kSettingsDSHidePageDots
                                          isNew:YES];
                pageDots.settingsSection = kSecPageDots;
                pageDots;
            }),

            [[Package alloc] initWithIdentifier:@"com.cyanide.zero-wake-animation"
                                           name:@"Zero Wake Animation"
                               shortDescription:@"Snap on instantly when waking"
                                longDescription:@"Removes the fade-in animation when waking the display. The screen pops on at full brightness immediately."
                                        version:version
                                         author:@"kolbicz"
                                       category:@"SpringBoard"
                                     symbolName:@"moon.zzz.fill"
                                           kind:PackageInstallKindToggle
                                     enabledKey:kSettingsDSZeroWakeAnimation
                                          isNew:NO],

            [[Package alloc] initWithIdentifier:@"com.cyanide.zero-backlight-fade"
                                           name:@"Zero Backlight Fade"
                               shortDescription:@"Instant lock/unlock backlight"
                                longDescription:@"Cuts the backlight fade duration to zero so the display switches on or off instantly on lock and unlock."
                                        version:version
                                         author:@"kolbicz"
                                       category:@"SpringBoard"
                                     symbolName:@"sun.max.fill"
                                           kind:PackageInstallKindToggle
                                     enabledKey:kSettingsDSZeroBacklightFade
                                          isNew:NO],

            [[Package alloc] initWithIdentifier:@"com.cyanide.double-tap-to-lock"
                                           name:@"Double-Tap to Lock"
                               shortDescription:@"Lock with a wallpaper double-tap"
                                longDescription:@"Double-tap an empty area of the Home Screen or Lock Screen background to lock the device. Version 1.1 excludes icons and the passcode screen, fixing accidental locks while opening apps or entering a passcode."
                                        version:@"1.1"
                                         author:@"kolbicz"
                                       category:@"SpringBoard"
                                     symbolName:@"hand.tap.fill"
                                           kind:PackageInstallKindToggle
                                     enabledKey:kSettingsDSDoubleTapToLock
                                          isNew:NO],

            ({
                Package *drag = [[Package alloc] initWithIdentifier:@"com.cyanide.drag-coefficient"
                                                               name:@"Drag Coefficient"
                                                   shortDescription:@"Custom SpringBoard animation speed multiplier"
                                                    longDescription:@"Overrides _UIAnimationDragCoefficient in SpringBoard to make all UIKit spring animations faster or slower.\n\nSet the coefficient in the Drag Coefficient settings panel. 50% = 0.50× (2× faster), 25% = 0.25× (4× faster), 100% = stock.\n\nOriginally from kolbicz/DarkSword-Tweaks."
                                                            version:@"1.1"
                                                             author:@"kolbicz"
                                                           category:@"SpringBoard"
                                                         symbolName:@"dial.medium.fill"
                                                               kind:PackageInstallKindToggle
                                                         enabledKey:kSettingsDSDragCoefficientEnabled
                                                              isNew:NO];
                drag.settingsSection = kSecDragCoefficient;
                drag;
            }),

            // Higher-risk/manual packages last so their warnings sit below core tweaks.
#if CYANIDE_EXPERIMENTAL_TWEAKS_AVAILABLE
#endif
            axon,
#if CYANIDE_EXPERIMENTAL_TWEAKS_AVAILABLE
            stageStrip,
            fastLockXLite,
#endif
            locationSim,
            snowboardLite,
            liveWP,
            appSwitcherGrid,
            floatingDock,
            lockedPreviews,
            carrierAlias,
            cylinder,
            circleIcons,
            ccToggles,
            clearBackgrounds,
            force120,
            iconLayoutBackup,
            foldFX,
            autoClose,
            carPlayWithoutSiri,
            quickLoader,
        ];
        for (Package *pkg in list) {
            NSString *reason = catalog_ios27_reason(pkg);
            if (!reason) continue;
            pkg.installDisabledReason = reason;
            pkg.unstableWarning = reason;   // the banner on the package page
        }
    });
    NSArray<Package *> *repoPackages = [self repoPackages];
    if (repoPackages.count == 0) return list;
    return [list arrayByAddingObjectsFromArray:repoPackages];
}

+ (NSArray<NSString *> *)categoriesInOrder
{
    NSArray<NSString *> *preferred = @[
        @"In Development",
        @"Beta",
        @"Experimental",
        @"Status Bar",
        @"Home Screen",
        @"Theming",
        @"SpringBoard",
        @"System",
        @"JavaScript Tweaks",
    ];
    NSMutableArray<NSString *> *all = [NSMutableArray array];
    for (Package *p in [self allPackages]) {
        if (![all containsObject:p.category]) [all addObject:p.category];
    }
    NSMutableArray<NSString *> *order = [NSMutableArray array];
    for (NSString *cat in preferred) {
        if ([all containsObject:cat]) [order addObject:cat];
    }
    for (NSString *cat in all) {
        if (![order containsObject:cat]) [order addObject:cat];
    }
    return order;
}

+ (NSDictionary<NSString *, NSArray<Package *> *> *)packagesByCategory
{
    NSMutableDictionary<NSString *, NSMutableArray<Package *> *> *buckets = [NSMutableDictionary dictionary];
    for (Package *p in [self allPackages]) {
        NSMutableArray<Package *> *bucket = buckets[p.category];
        if (!bucket) {
            bucket = [NSMutableArray array];
            buckets[p.category] = bucket;
        }
        [bucket addObject:p];
    }
    return buckets;
}

@end
