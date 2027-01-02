## Install

**For iOS 27.0 to 27.2.1 only.** Check [Supported devices](#supported-devices) first.

<h3 align="center">
<a href="https://altdirect.app/?url=https://raw.githubusercontent.com/kolbicz/Cyanide-terminus/main/source.json"><img src="https://altdirect.app/assets/png/AltSource_Blue.png" width="200" alt="Add AltSource"></a>
&nbsp;
<a href="https://github.com/kolbicz/Cyanide-terminus/releases"><img src="https://altdirect.app/assets/png/Download_Blue.png" width="200" alt="Download the IPA"></a>
&nbsp;
<a href="https://flekstore.com/Cyanide"><img src="screenshots/flekstore-badge.png" width="200" alt="Install from FlekSt0re"></a>
</h3>

Open this page on your iPhone or iPad. **Add AltSource** adds the source in AltStore,
SideStore and others (via [AltDirect](https://altdirect.app)), or add it by hand:

```
https://raw.githubusercontent.com/kolbicz/Cyanide-terminus/main/source.json
```

**Download .ipa** opens the releases, so you can sign Cyanide yourself. **Install from
FlekSt0re** opens Cyanide on [FlekStore](https://flekstore.com/Cyanide).

## Supported devices

**Selected iPhones and iPads on iOS 27.0 – 27.2.1, through the Terminus ANE primitive.** Each model and build needs its own offsets, so only the ones listed here work.

| | |
| --- | --- |
| 🧪 Terminus (beta) — iPhones | Tweaks confirmed through Beta 11: iPhone 11 on **27.2**; iPhone 11 Pro on **27.2.1**; iPhone 12, 12 mini, 12 Pro and 12 Pro Max on **27.0.1**, and the 12 Pro on **27.0**; iPhone 13 on **27.0** and **27.2.1**; iPhone 13 Pro and 13 Pro Max on **27.0.1**; iPhone 14 on **27.0.1** and **27.2.1**; iPhone 14 Pro on **27.0** and **27.0.1**; iPhone 15 Pro on **27.2.1**; iPhone 15 Pro Max on **27.0.1**, **27.2** and **27.2.1**; iPhone 16 on **27.2.1**; iPhone 16 Pro on **27.0.1** and **27.2.1**; iPhone 16 Pro Max on **27.0.1** and **27.2.1**; iPhone 17 on **27.0**, **27.0.1**, **27.2** and **27.2.1**; iPhone 17 Pro on **27.0**, **27.0.1** and **27.2.1**; iPhone 17 Pro Max on **27.0**, **27.0.1**, **27.2** and **27.2.1**; iPhone Air on **27.0** and **27.0.1**; iPhone 18 Pro on **27.0.1**, **27.2** and **27.2.1**; iPhone 18 Pro Max on **27.0.1**, **27.2** and **27.2.1**; iPhone Duo on **27.2.1**. See [Beta 11](https://github.com/kolbicz/Cyanide-terminus/releases/tag/beta-11). |
| 🧪 Terminus (beta) — iPads | iPad Air 4 (`iPad13,1`) on **27.0**; iPad Air 5 (`iPad13,16`, `iPad13,17`) on **27.0**, and `iPad13,17` on **27.0.1**; iPad Pro 11-inch M1 (`iPad13,6`) on **27.0.1**; iPad (A16) Wi-Fi (`iPad15,7`) on **27.2**; iPad mini (A17 Pro) Wi-Fi + Cellular (`iPad16,2`) on **27.0.1**; iPad Pro 11-inch M4 (`iPad16,3`) on **27.2.1**; iPad Pro 13-inch M4 (`iPad16,5`) on **27.0** and **27.0.1**; iPad Pro 11-inch M5 (`iPad17,1`) on **27.0** and **27.0.1**; iPad Pro 13-inch M5 (`iPad17,4`) on **27.0.1**. |
| 🧪 Terminus (new in Beta 12) | Tweaks confirmed with test builds of [Beta 12](https://github.com/kolbicz/Cyanide-terminus/releases/tag/beta-12); these need Beta 12 or later: iPhone 12 mini (`iPhone13,1`) on **27.2.1** (`24B156`), iPad Pro 11-inch M1 (`iPad13,4`) on **27.2.1** (`24B156`) and iPad Air 4 (`iPad13,1`) on **27.2** (`24B119`). Testers have since confirmed the iPhone 11 (`iPhone12,1`) on **27.2.1** (`24B156`), the iPhone 12 mini (`iPhone13,1`) on **27.2** (`24B119`), the iPhone 12 Pro Max (`iPhone13,4`) on **27.2** (`24B119`), the iPhone 12 (`iPhone13,2`) on **27.2.1** (`24B156`) and the iPad mini (A20 Pro) Wi-Fi + Cellular (`iPad19,2`) on **27.2.1** (`24B8156`). |
| 🧪 Terminus (Experimental) | Every other model/build pair that the [support matrix](SUPPORT-MATRIX.md) marks Experimental may be tried by enabling Experimental mode. They have not been confirmed on a device unless listed above, and a run may fail or restart it. |
| 🧪 Terminus (iOS betas) | Other iOS 27 beta builds admit kernel access and tools that change files. Since Beta 12, tweaks can turn on there too if the check during the run (live proof) passes. Already confirmed: iPhone 16 Pro Max (`iPhone17,2`) on 27.2 beta 2 (`24B5089g`), iPhone 16 Pro (`iPhone17,1`) on 27.0 beta 4 (`24A5390f`, Beta 12 or later), iPad Air 5 (`iPad13,16`) on 27.0 beta 8 (`24A5430a`, Beta 12 or later) and iPad Pro 13-inch M5 (`iPad17,3`) on 27.0 beta 4 (`24A5390f`). |
| 🧪 Terminus (A13, preliminary) | iPhone 11 / 11 Pro / 11 Pro Max / SE (2nd generation) on **27.0.1** (`24A446`) and **27.0** (`24A437`), and the iPhone 11 on its release candidate (`24A435`) are admitted for tester validation. The iPhone 11 on 27.0.1 still stops before kernel access ([#53](https://github.com/kolbicz/Cyanide-terminus/issues/53)); the others have not been run. iPhone 11 Pro on 27.2.1 is confirmed above; on the iPhone 11 Pro Max with 27.2.1, kernel access and a wallpaper import worked, but tweaks are untested ([#299](https://github.com/kolbicz/Cyanide-terminus/issues/299)). |
| ❌ Not supported | iOS 26 and earlier, iOS **27.3** and later including its betas, A12 iPads (`iPad8,*` and `iPad11,*`: ANE subtype 1 has no carrier plan), and any pair the [support matrix](SUPPORT-MATRIX.md) does not list as Supported or Experimental. |

**Find your device:** the [device search](https://kolbicz.github.io/Cyanide-terminus/) shows what to expect on your model and iOS version, with the tester reports. The same list is in the [support matrix](SUPPORT-MATRIX.md#find-your-device).

**Device not listed?** The [support matrix](SUPPORT-MATRIX.md) lists every model and build with a kernel profile and how it is admitted, including the Experimental ones. On iOS 27 each device and build needs its own offsets. See [Adding a device](CONTRIBUTING-offsets.md): you can request yours from the app's **Share Device Info** button, derive offsets from Apple's kernelcache without the device, or test unverified profiles.

**Memory Integrity Enforcement (iPhone 17 / A19 and M5) does not block the Terminus ANE primitive.** On iOS 27, Cyanide uses [Terminus](https://github.com/Revealer-team/Terminus) and admits only exact machine/build pairs whose kernel offsets and ANE geometry have been ported. The iPhone 17 Pro Max has now been run on-device and applies tweaks; the A13 SpringBoard Legacy RemoteCall path is enabled and the iPhone 11 Pro applied a tweak in testing. Unknown iOS 27 targets fail before ANE initialization.

> **Terminus status (Beta 12, iOS 27 is early beta — expect breakage):** Beta 5 moved the primitive to the newer upstream Terminus core. On the iPhone 11 Pro (27.2.1) it passes kernel read/write, the A13 Legacy RemoteCall and target-memory self-tests, and a Zero Wake Animation run; steady-state A13 calls now use the socket carrier, cutting the self-test from 132 s to 39.5 s and the Hide App Library run to 65 s without restarting SpringBoard. The same A13 path is enabled on 27.2, but other A13 models and builds have not been run on-device. A13 on 27.0.1 (`24A446`) and 27.0 (`24A437`) is preliminary and failed on a tester's iPhone 11 with 27.0.1. On the iPhone 17 Pro Max (27.0.1) the new core, live layout resolver and 42-bit Duo RemoteCall self-tests pass, including handler cleanup, and a 3,355-call tweak run completed in 23.0 s after the RemoteCall speed fix. **The iPad Air 5 (`iPad13,17`) is supported from Beta 6 on 27.0 and 27.0.1; almost every other iPad can be tried in Experimental mode.** Other device results in the table come from earlier betas unless a confirmed-device row lists them. The 39-bit Legacy RemoteCall engine now backs A13 sessions; the 42-bit path still uses Cyanide's existing orchestration layer.

**On iOS 17.0 – 18.7.1 or 26.0 – 26.0.1?** Use
[Cyanide 1.x](https://github.com/kolbicz/Cyanide/releases/latest) instead. This
version only runs on iOS 27.

Cyanide does not jailbreak the device: tweaks are applied in memory for the
current boot. It is tied to exact machine and build profiles, and refuses to run
on anything else.

## Tweaks

Installed from the in-app Installer, except the one-shot tweaks under
[Settings → One-Time Changes](#settings--one-time-changes). Most tweaks are applied in memory for the
current boot, and a respring undoes them. A few write files or system settings
that last beyond a respring or reboot: the OTA blocker, the call recording
sound, Passcode Style, Lock Screen Timeout, Parallax, AirDrop for
Everyone, Automation Banners, Watch Pairing, Supervision and the Daemon Manager stay until you switch them off in Cyanide, and
the Cache Cleaner deletes what you select.

On iOS 27 (Terminus), **OTA Updates**, **Supervision**, **Watch Pairing Override**,
**MobileGestalt** and **Call Recording Sound** use Terminus sandbox-extension
tokens for `/` and `/private/var` plus APFS inode owner/mode writes, so they edit
data-volume files rather than the sealed system volume. They are enabled in the
UI but **not yet tested on a physical device** (see
[FILE-BASED-TWEAKS-PLAN.md](FILE-BASED-TWEAKS-PLAN.md) for verification steps and
remaining tools). Block Updates
in **OTA Updates** was tested on an iPhone 11 Pro with 27.2.1.

StatBar, NSBar, NiceBar Lite, Axon Lite, Gravity Lite and Dynamic Stage Lite are
no longer offered. They only worked while Cyanide stayed open. For tweaks like
these on iOS 27, see [jinsb](https://github.com/34306/jinsb), a separate app.

### Home Screen

| Tweak | What it does |
| --- | --- |
| **SBCustomizer** | Custom dock, grid, and app placement |
| **Home Layout Extras** | Extra home/dock padding and icon scaling. Badges match the icon size, or get a size of their own |

### SpringBoard

| Tweak | What it does |
| --- | --- |
| **App Switcher Grid** | Grid-style app switcher |
| **Auto-Close Switcher Cards** | Remove an app's switcher card when it quits |
| **iPad Dock** | iPad-style Dock with the App Library button. Choose how many recent apps it shows (1 to 8), or turn them or the App Library button off, and set its distance from the bottom |
| **Locked App Previews** | Notification previews for apps locked with Face ID (iOS 18+) |
| **CarPlay without Siri** | Lifts iOS 18's "To use CarPlay, enable Siri" lock-out while Siri stays off. Run it while the car is connected; CarPlay is then kept running for the next connections, until a restart (new, not tested in a car yet): Control Center button, Shortcuts action (for a "When CarPlay connects" automation), `cyanide://carplay` or Run |
| **QuickLoader** | Executes custom .js code |
| **Disable App Library** | Remove the App Library page |
| **Disable Today View** | Remove the widgets page left of the first home screen page |
| **Disable Icon Fly-In** | Skip the icon spring animation |
| **Carrier Alias** | Your own names for your carriers, on one or two lines; only the label changes |
| **Cylinder** | All 62 of Cylinder's page effects and nine more, played as you swipe between home screen pages |
| **PlsDontCrack** | iPhone Duo: icons follow the hinge while the phone is folded or opened, with eight effects that replace iOS's own or combine with it |
| **Circle Icons** | Round app and folder icons on the home screen and in the Dock, from slightly rounder to a full circle. Choose where: Home Screen, Dock, open folders, App Library |
| **CC Toggles** | Three Control Center buttons that work at once, without opening Cyanide: Location Services on or off, respring, and reboot |
| **Clear Backgrounds** | Folders without their glass background, closed, open or both |
| **Force 120 Hz** | Asks for 120 Hz whenever something moves, in apps and, if you like, on the Home Screen. For 120 Hz screens; uses more battery |
| **Icon Layout Backup** | Save where your icons are each time you open an app or lock the device, and bring them back after a respring or restart. Export the layout as a file, or import one |
| **Hide New App Dots** | No blue dot next to new or updated apps |
| **Hide Dock Background** | No glass or blur behind the Dock icons, or a color of your own, solid or see-through |
| **Spotlight Dismiss** | Go home from something you opened in Spotlight, and you land on the Home Screen instead of the search. iPhone only |
| **Hide Page Dots** | No page dots on the Home Screen; the Search button stays. Optionally keeps the empty slider in view |
| **Zero Wake Animation** | Snap on instantly when waking |
| **Zero Backlight Fade** | Instant lock/unlock backlight |
| **Double-Tap to Lock** | Lock with a wallpaper double-tap |
| **Drag Coefficient** | Custom SpringBoard animation speed multiplier |

### Theming

| Tweak | What it does |
| --- | --- |
| **SnowBoard Lite** | Local SnowBoard-style icon themes |
| **LiveWP** | Video wallpaper for Home and Lock Screen |

### System

| Tweak | What it does |
| --- | --- |
| **Powercuff** | Slows the CPU and GPU down by simulating heat. A manual tool in Settings → System, not part of a run; stays on until you turn it off or restart |
| **Location Simulator** | CoreLocation static point simulation, plus a Location Services on/off switch |
| **Supervision** | Mark the device as supervised (organization "Cyanide"), so supervised-only profile restrictions can be installed |
| **Hotspot TTL / Hop Limit** | Experimental in-memory IPv4 TTL / IPv6 hop-limit controls and diagnostics. The globals are resolved from each exact kernelcache via its sysctl table, so the tool follows kernel changes without a per-build address table |

### Beta

| Tweak | What it does |
| --- | --- |
| **FastLockX Lite** | Face ID retry + unlock controls |

## Tools

On iOS 27, Wallet Card Art, Tendies and Passcode Style open files through
hotd0g under `/private/var/mobile`, so they need no exploit run. The File
Browser no longer uses hotd0g: it starts at `/` and needs Terminus kernel
access (or this boot's cached root tokens) to lift its sandbox. Its optional
read-only Root Access is available on supported devices. To back up app data or
clean app caches on iOS 27, use [WQ Files](https://github.com/kolbicz/WQFiles),
which needs no kernel access.

System Info works on iOS 27 without its app sizes list. Its battery details
need kernel access, and it asks before starting a run. The Reboot button needs a
Run since Cyanide was last opened.

### Settings → Lara

Ideas from [lara](https://github.com/rooootdev/lara) by rooootdev, ported with
his permission.

| Tool | What it does |
| --- | --- |
| **Performance HUD** | Core Animation's frame-rate and GPU overlay, until you turn it off or restart |
| **Debug Overlay** | Apple's internal UIKit inspector; double-tap the status bar to open it |
| **Upside Down** | Let the Home Screen and Lock Screen rotate upside down |
| **Hidden Settings** | Hidden iOS preferences |
| **JIT Enabler** | Open a development-signed app with JIT (emulators and similar) |
| **3-App Limit** | Free the 3-app slots of a free Apple ID's sideloaded apps |
| **Wallet Card Art** | Replace a Wallet card's picture with your own (cosmetic, restorable) |
| **App Decrypt** | Make a decrypted IPA of an installed App Store app |
| **Font Overwrite** | Replace the system font, its italic and monospaced variants, or the Lock Screen clock, in memory only; plain fonts are adapted on the device |
| **MobileGestalt** | Change the values iOS uses to decide which features your device has |
| **Tendies Wallpapers** | Import `.tendies` wallpapers |

### Settings → One-Time Changes

These write a file or setting once, so they are not in the Installer.

| Tweak | What it does |
| --- | --- |
| **Lock Screen Timeout** | Keep the lock screen awake longer |
| **Parallax** | Stop the wallpaper and icons from moving when you tilt the phone (iOS 27) |
| **AirDrop for Everyone** | Remove the 10-minute limit on receiving from everyone (iOS 27) |
| **Automation Banners** | Hide Shortcuts' "Running your automation" banner |
| **Passcode Style** | Custom Lock Screen passcode keypad artwork |
| **OTA Updates** | Enable or disable over-the-air system updates. Where iOS 27 forces its update services on, it blocks their update checks instead |
| **Watch Pairing** | Pair a newer watch or revive an older one |
| **Call Recording Sound** | Silence disclosure start/stop sounds |
| **Hide Home Bar** | Hide the bottom home indicator, until the next respring |
| **Landscape Lock** | Lock the rotation in landscape, which Control Center can't do on an iPhone. Stays until you turn it off |

### Settings → System

| Tool | What it does |
| --- | --- |
| **Process Viewer** | Userspace process snapshots, live metrics and details; Force Quit uses the kernel-backed viewer (not on iOS 27) |
| **File Browser** | Browse the file system, with a plist editor and optional read-only root access |
| **Daemon Manager** | Turn system daemons off or on (persists) |
| **System Info** | Device, battery and kernel access details |
| **Cache Cleaner** | Delete selected caches. On iOS 27 it is called **System Cleanup** and only deletes crash logs; use [WQ Files](https://github.com/kolbicz/WQFiles) for app caches |

Process Viewer uses MetricMeasurement userspace APIs. Opening and refreshing it
does not start Terminus or acquire kernel R/W. The timer button sets **Auto
Refresh** to Off, 1, 2, 5 or 10 seconds; it pauses while the viewer or app is
in the background, and captures never overlap.

**Location Services** can also be switched with a Shortcuts / Action button
action (iOS 17 and later), which opens Cyanide.

**Respring** and **Reboot** are also Shortcuts / Siri / Action button actions
(iOS 17 and later), and can be opened as `cyanide://respring` and
`cyanide://reboot` links once "Respring and reboot links" is on. Reboot needs
kernel access from an earlier run.

The three **CC Toggles** buttons in Control Center (iOS 18) do the same without
opening Cyanide. They need one Cyanide run after each respring or restart.

**CarPlay without Siri** is also a Control Center button (iOS 18), a Shortcuts
action and a `cyanide://carplay` link. For hands-free use, create a personal
automation in Shortcuts: **CarPlay → Connects → Run Immediately**, with the
"CarPlay without Siri" action. It needs the package turned on and kernel
access from an earlier run.

## Options

Under **Settings → Launch Options**:

| Option | |
| --- | --- |
| **Auto-retry failed chain runs** | Re-run the chain automatically after a miss, up to an attempt cap. |
| **Controlled panic on injection wedge** | Diagnostic: write the log and panic on purpose instead of waiting for a watchdog reset. |
| **Tweak apply speed** | Compatible / Fast / Fastest. Higher settings cut the delay paid between the remote calls that apply a tweak. |
| **Verbose logging** | Full RemoteCall internals in the log, for bug reports. |
| **Location Services links** | Allow `cyanide://location-services` links (off by default). |
| **Respring and reboot links** | Allow `cyanide://respring` and `cyanide://reboot` links (off by default). |
| **Repo sources** | Show or hide the Sources tab and repo tweaks. |
| **Apply Installer changes right away** | With saved kernel access, activating or deactivating a tweak applies just that tweak at once instead of queueing it (on by default). |
| **Keep app alive in background** | Lets scripts with timers and longer tasks go on while Cyanide is in the background. |

Each tweak has its own section in Settings once installed.

## Project status

This repository is a fork of
[`zeroxjf/cyanide`](https://github.com/zeroxjf/cyanide), maintained by
[Kolbicz](https://github.com/kolbicz). Maintenance is focused primarily on
Kolbicz-based tweaks. No other changes are planned, and support is not provided
for tweaks that are not maintained by Kolbicz.

The original Cyanide project is no longer maintained by `zeroxjf`. Anyone may
fork this repository and continue development in accordance with the license.
The original authors and upstream projects remain credited below.

The old README is preserved below for historical context and build details.
Some of its information may be outdated.

<details>
<summary>Archived project README</summary>

<p align="center">
  <img src="https://raw.githubusercontent.com/kolbicz/Cyanide-terminus/main/Cyanide/Assets.xcassets/AppIcon.appiconset/icon-ios-1024x1024.png" alt="Cyanide" width="160">
</p>

<h1 align="center">Cyanide</h1>

**By [@zeroxjf](https://github.com/zeroxjf)** — an iOS tweak runner built on top of the Terminus kernel r/w primitive.

Cyanide is a fork of [`wh1te4ever/darksword-kexploit-fun`](https://github.com/wh1te4ever/darksword-kexploit-fun)
for iOS kernel research. This version no longer contains the DarkSword exploit:
on iOS 27 it uses [Terminus](https://github.com/Revealer-team/Terminus). It adds an
Objective-C iOS app, restructures the UI as an Installer/Settings split, and
adds a few reliability fixes for repeated local testing.

## Project Status

As of v1.3.6, Patreon integration has been removed. All installable Cyanide
tweaks are free and no tweak access depends on account linking.

Previously unreleased work-in-progress tweak code has been opened under the
same AGPL-3.0 license as the rest of the project. Some unfinished entries remain
visible in the app so contributors can find them, but installation stays
disabled until someone finishes and verifies them.

`zeroxjf` is stepping away from active Cyanide development. The code is now
open under AGPL-3.0 so anyone can fork it, study it, reuse it, or continue it
under the license terms.

## Feedback

- [Report a bug](https://github.com/kolbicz/Cyanide-terminus/issues/new?template=bug_report.yml)
- [Request a feature](https://github.com/kolbicz/Cyanide-terminus/issues/new?template=feature_request.yml)

## Beta Tweaks

Beta tweaks are free and visible without account linking. They are unstable and
intended for testers who are comfortable with SpringBoard glitches, crashes, or
partial behavior.

## Tweaks

These tweaks have been tested on iOS 18.x and 26.x. Expect version drift in
SpringBoard and related daemons to break things on other releases.

### Home Screen Layout

- **SBCustomizer**: dock icon count (iPhone), home-screen columns/rows with an
  optional separate landscape grid on iPad, and hidden icon labels.
- **Home Layout Extras**: extra padding around the home grid and dock, plus
  per-icon scale for home and dock icons. Stacks on top of SBCustomizer.

### Performance

- **Powercuff**: CPU/GPU underclocking through simulated `thermalmonitord`
  pressure levels (nominal, light, moderate, heavy). Apply it or turn it off in
  Settings → System; it is never queued. Lasts until reboot.
  Port of [`rpetrich/Powercuff`](https://github.com/rpetrich/Powercuff).

### SpringBoard Tweaks

Ported from [`kolbicz/DarkSword-Tweaks`](https://github.com/kolbicz/DarkSword-Tweaks):

- **Disable App Library**: removes the App Library page past the last home screen.
- **Disable Icon Fly-In**: skips the spring-in animation when icons appear.
- **Zero Wake Animation**: snaps the display on instantly when waking.
- **Zero Backlight Fade**: instant lock/unlock backlight.
- **Double-Tap to Lock**: lock the device with a wallpaper double-tap.

### System Updates

- **Disable OTA Updates**: toggles the launchd OTA `disabled.plist` to block or
  unblock update prompts. Persists across reboots.
- **Block Updates** (iOS 27, where the update services can't be turned off):
  gives them an invalid update address and audience. Works after a restart and
  can also stop other Apple downloads. **Allow Updates Again** undoes it.
- **Remove Update Notice**: clears the Settings icon's update badge and any
  "update available" follow-ups still pending for Settings. The badge comes
  from SpringBoard's update-badge preference and the follow-ups live behind
  CoreFollowUp, so the clear runs inside SpringBoard (which holds the needed
  entitlement) and requires kernel access. It removes the notice, not the
  Software Update row itself. The button is only offered while Block Updates
  is on; the action refuses to run if the block is not fully in place.
- **Supervision** (Settings → Supervision): Activate / Deactivate set the
  `IsSupervised` flag in the configuration profiles'
  `CloudConfigurationDetails.plist`, with "Cyanide" as the organization. No
  device management is involved. Takes effect without a restart and persists
  across reboots; Deactivate restores the previous values, and a device
  supervised by a real organization is left alone.

### Beta

> ⚠︎ Work in progress — these may crash SpringBoard, glitch layout, work only
> partially, or need re-applying between builds.

- **FastLockX Lite**: keeps Face ID retry/unlock requests armed through
  SpringBoard timers so pickup-to-unlock can work after Cyanide closes.
- **SnowBoard Lite**: imports SnowBoard/IconBundles-style theme folders or
  archives into Cyanide's local theme library, then applies the selected theme
  once: nothing keeps running, and a respring undoes it. Covers the Home Screen,
  Dock, folders and App Library. Ported from
  [`d1y/cyanide-ios`](https://github.com/d1y/cyanide-ios).
- **LiveWP**: copies a selected MP4/MOV/M4V into Cyanide's app container and
  plays it behind SpringBoard's home and lock screen windows. The player and
  its repair and sleep/wake handling live in SpringBoard, so the video keeps
  running after Cyanide closes until LiveWP is turned off or SpringBoard
  restarts. Ported from
  [`d1y/cyanide-ios`](https://github.com/d1y/cyanide-ios).
- **Watch Pairing Override**: edits the watchOS pairing range stored on the
  iPhone so you can pair a newer Apple Watch or revive an older one. Persists
  across reboots; respring before pairing.
- **Location Simulator**: drives Apple's CoreLocation simulation path from a
  RemoteCall host process and sets a static target coordinate. Simulated
  locations may violate app terms, platform rules, game rules, ride-share or
  delivery policies, or local law depending on how they are used. Use only where
  you have permission; you are responsible for your use and apply or restore it
  at your own risk. It may also affect location-tied system behavior such as
  time zone/date/time handling and can have unintended consequences; only use it
  if you know what you're doing. Credits: `kolbicz` provided the
  RemoteCall/CLSimulationManager GPS spoofer prototype, and `ezzuldinSt`'s
  LSpoof provided the app-side spoofing, picker, bookmarks, and route-simulation
  reference.
- **Call Recording Sound**: replaces the CallServices
  `StartDisclosureWithTone.m4a`, optional `StartDisclosure.caf` and
  `StopDisclosure.caf` audio files with silence matched to each original's
  duration, sample rate, channels and format. The installed file is read back
  and decoded to verify that it really is silent. Cyanide backs up the first
  originals into its app container before replacement, and Restore only
  replaces files that are still silent, so a newer original installed by an
  iOS update is left alone. This is still a persistent system-file edit under
  `/var/mobile/Library/CallServices/Greetings/default`. Disclosure sounds may be
  legally required where you live; you are responsible for your use and should
  restore the originals before removing Cyanide if you want Cyanide's backups
  written back. Credits: `YangJiiii` (`@duongduong0908`) for the EnsWilde and
  Disable Call Recording BookRestore reference tools, and `@Little_34306` as
  credited by the original projects for the Disable Call Recording concept.
  The audio-matched silence, verification, optional file and restore guard
  follow [Regitela](https://github.com/ichitaso/Regitela) by `ichitaso`
  (GPL-3.0), which credits AirBeep by `LinkPass888` (GPL-3.0) and
  AirliftSilence by `YiHoooong` (MIT).

### In Development

> These entries are visible but not installable because they do not work yet.
> Their app/source paths are left in place so someone can pick them up later.

- **Signal Readouts**: unfinished status-bar numeric signal readouts.
- **TypeBanner**: unfinished iMessage typing banner experiment.
- **Notification Island**: unfinished Dynamic Island notification mirror.
- **IPA Decryptor**: unfinished local IPA decryptor workflow.

## Supported Targets

Tested target range:

- iOS/iPadOS 17.0 through 18.7.1
- iOS/iPadOS 26.0 through 26.0.1
- A19/M5 devices are not supported

The kernel bugs used here, `CVE-2025-43510` and `CVE-2025-43520`, were fixed in
iOS/iPadOS 18.7.2 and 26.1. Later builds are outside this kernel exploit window.

## What This Fork Changes

- Cleans shared exploit state before each attempt.
- Matches the target process with an explicit marker.
- Validates sockets before using the spray path.
- Treats missed races as retryable failures instead of hard failures.
- Tightens the A18/M4 `pe_v2` path with initialized target-file contents,
  stable local remap addresses, bounded page freeing, socket-spray preflight
  checks, and controlled zone-trim retries.

## Kernel Research Features

- Escape the app sandbox.
- Control or crash userspace processes from the app.
- Change UID, GID, and sticky bits on target files.
- Disable ASLR by setting `P_DISABLE_ASLR` in `launchd`'s `proc->p_flag`.

## Credits

- [`opa334`](https://github.com/opa334): original [`darksword-kexploit`](https://github.com/opa334/darksword-kexploit), ChOma, and XPF — the kernel r/w primitive Cyanide 1.x is built on. This version uses Terminus instead, which still relies on XPF.
- [Terminus](https://github.com/Revealer-team/Terminus) by the Revealer team: the iOS 27 kernel read/write primitive, KASLR resolver and RemoteCall code Cyanide uses on iOS 27 (GPL-3.0). See the [Terminus credits](https://github.com/Revealer-team/Terminus#credits) for everyone involved.
- [FilzaJailed27](https://github.com/34306/FilzaJailed27) by [Huy Nguyen](https://github.com/34306) (`@Little_34306`): the sandbox token method Cyanide's root file access on iOS 27 is based on. See the [FilzaJailed27 credits](https://github.com/34306/FilzaJailed27#credit) for the full list.
- [hotd0g](https://github.com/lostfnm/hotd0g) by Simon Münch (`lostfnm`): file access on iOS 27 without the exploit, taken from [WQ Files](https://github.com/kolbicz/WQFiles) (GPL-3.0-or-later).
- [Cylinder](https://github.com/rweichler/cylinder) by Reed Weichler and [Cylinder-Reborn](https://github.com/ryannair05/Cylinder-Reborn) by Ryan Nair (MIT): the effect scripts Cylinder plays, by Beta382, cylgom, gertab, JGTweaks, KnifeOfPi, Qaanol, r_idn, rweichler, supermamon and ViktorX11.
- [Cylinder Live](https://github.com/Ping-2o/lara-f2/pull/238) by [`ossieandco`](https://github.com/ossieandco) (lara-f2, AGPL-3.0): the approach of baking the effects to keyframes and playing them inside SpringBoard with no injected code, and the SpringBoard side of Cylinder (`cylinder.m`), which is adapted from it.
- [`ossieandco`](https://github.com/ossieandco): PlsDontCrack and its fold effects, and the iPhone Duo support in Cylinder and the Home Screen grid.
- [Lua](https://www.lua.org) 5.5.1 by Lua.org, PUC-Rio (MIT): runs those scripts.
- [Stasis](https://github.com/forcequitOS/Stasis) by `forcequitOS` (MIT, © 2025 Taj • forcequitOS), based on OTADisabler by `ichitaso`: the settings Block Updates uses on iOS 27.
- [Facet](https://github.com/huami1314/Facet) by `huamidev`, which credits [Nugget](https://github.com/leminlimez/Nugget) by `leminlimez`: the setting names for Parallax and AirDrop for Everyone.
- [SysMetricMeasurement](https://github.com/abooodix0/SysMetricMeasurement) by `abooodix0`: the research behind the Process Viewer, which reads processes without kernel access.
- [`wh1te4ever`](https://github.com/wh1te4ever): [`kfun` / `darksword-kexploit-fun`](https://github.com/wh1te4ever/darksword-kexploit-fun) — the RemoteCall implementation that lets a sideloaded app apply tweaks inside SpringBoard. Cyanide is a fork of this project.
- [`rooootdev`](https://github.com/rooootdev): working kexploit behavior used to stabilize this fork, and [lara](https://github.com/rooootdev/lara), whose ideas App Decrypt, SpringBoard Tools and Font Overwrite are ported from (with permission).
- [`neonmodder123`](https://github.com/neonmodder123): Web Respring method.
- [`kolbicz`](https://github.com/kolbicz): OTA Disabler, SpringBoard tweaks, and
  the RemoteCall/CLSimulationManager GPS spoofer prototype used as the starting
  point for Location Simulator.
- `ezzuldinSt`: LSpoof app-side `CLLocationManager` spoofing, picker,
  bookmarks, and route-simulation reference used while shaping Location
  Simulator.
- `YangJiiii` (`@duongduong0908`): EnsWilde and Disable Call Recording
  BookRestore reference tools used while shaping Call Recording Sound.
- `@Little_34306`: credited by the original call-recording projects for the
  Disable Call Recording concept.
- [`ichitaso`](https://github.com/ichitaso): [Regitela](https://github.com/ichitaso/Regitela)
  (GPL-3.0), for the existing-RegionInfo-key safety handling and the
  audio-matched call-tone silence, read-back verification and restore guard
  ported into Cyanide.
- `LinkPass888`: AirBeep (GPL-3.0), credited by Regitela for the call-tone file
  list and read-back check.
- `YiHoooong`: AirliftSilence (MIT), credited by Regitela for the call-tone
  idea.
- [`rpetrich`](https://github.com/rpetrich): Powercuff.
- [Julio Verne](https://github.com/julioverne): the original [Gravity](https://github.com/julioverne/Gravity) tweak that Gravity Lite is a core port of.
- [`d1y`](https://x.com/chenhonzhou): [`cyanide-ios`](https://github.com/d1y/cyanide-ios)
  AGPL-3.0 sources used for the NSBar, NiceBar Lite, SnowBoard Lite, and
  LiveWP ports.
- Banana ([`hxhlb/cyanide`](https://github.com/hxhlb/cyanide)): iPad Dock, ported with changes for iOS 18 and a separate App Library for the Dock.
- [`tomt000`](https://github.com/tomt000): [Dynamic Stage](https://havoc.app/package/dynamicstage) — the original Stage Manager-for-iPhone tweak whose split-view + scene-hosting design Dynamic Stage Lite re-implements over RemoteCall.

### UI inspiration

- The classic [Installer.app](https://github.com/AppTapp/Installer-3) (Ripdev & Nullriver Software, now maintained by AppTapp and the Legacy Jailbreak community) — the iPhoneOS 1 package-manager look that the Cyanide Installer tab is modeled after.
- The [Sileo Project](https://github.com/Sileo/Sileo) (the Sileo Team) — the queue → review → confirm install flow and the bottom queue-popup pattern.

## Build

```sh
./scripts/build.sh
```

The build script uses the `Cyanide` scheme, disables code signing, and writes
an unsigned IPA to:

```text
build/Cyanide.ipa
```

Equivalent manual build:

```sh
xcodebuild \
  -project Cyanide.xcodeproj \
  -scheme Cyanide \
  -sdk iphoneos \
  -configuration Debug \
  CODE_SIGNING_ALLOWED=NO \
  build
```

## License

Cyanide is licensed under **AGPL-3.0**. See [`LICENSE`](LICENSE).

The iOS 27 support includes and adapts code from
[Terminus](https://github.com/Revealer-team/Terminus), Copyright (C) 2026
Terminus contributors. Those parts remain under **GPL-3.0**; section 13 of both
licenses permits combining them. They are the
[`Cyanide/terminus`](Cyanide/terminus) folder, plus the parts of
`Cyanide/TaskRop` and `Cyanide/kexploit/kutils.m` marked in those files. See the
[notice](Cyanide/terminus/NOTICE-Terminus.txt), the
[GPL-3.0 text](Cyanide/terminus/LICENSE-Terminus-GPL-3.0.txt) and the
[list of changes](Cyanide/terminus/PROVENANCE.txt). The app shows the same texts
under Settings → About → Licenses.

`Cyanide/utils/WQHotdog.h` and `WQHotdog.m` come from
[WQ Files](https://github.com/kolbicz/WQFiles) and
[hotd0g](https://github.com/lostfnm/hotd0g) and remain under
**GPL-3.0-or-later**.

PlsDontCrack is Copyright (C) 2026 George Barnes
([`ossieandco`](https://github.com/ossieandco)), under AGPL-3.0. See the
[notice](Cyanide/NOTICE-PlsDontCrack.txt).

Cylinder's effect scripts and Lua are under the **MIT License**:
[Cylinder](Cyanide/LICENSE-Cylinder), [Lua](Cyanide/LICENSE-Lua).

The NSBar, NiceBar Lite, SnowBoard Lite, and LiveWP ports adapt AGPL-3.0 code
from [`d1y/cyanide-ios`](https://github.com/d1y/cyanide-ios) and remain in the
AGPL-covered tree.

## JavaScript Tweaks

Cyanide includes two JavaScript tweak runners contributed by Iggy05:

- **QuickLoader** imports a local `.js` file from Files and exposes declared
  `@param` values as settings rows.
- **RepoTweaks Store** imports HTTPS JSON repositories and downloads selected
  JavaScript tweaks from those sources. Cyanide seeds MinePlayer16's source at
  `https://raw.githubusercontent.com/MinePlayer16/MinePlayer16.github.io/refs/heads/main/repotweaks.json`
  by default.

Only run scripts and repositories you trust; JavaScript tweaks can call Cyanide
RemoteCall helpers and may destabilize SpringBoard if the script is buggy.


</details>
