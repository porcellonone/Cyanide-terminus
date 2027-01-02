# Cyanide Terminus — Beta 10

> ⚠️ **Still an early beta.** On iOS 27, a tweak run can crash or restart your device. Most tweaks last until the next respring or reboot, but tools that change files or settings, such as Block Updates, Supervision and MobileGestalt, stay on until you undo them. Back up anything important first.

Beta 10 adds Circle Icons and lets almost every iPad with iOS 27 try Cyanide in Experimental mode. SnowBoard Lite now sets its icons once instead of running all the time. Six live tweaks are gone; for those, we recommend jinsb.

The app shows this beta as version 2.0.12. Beta 9 was 2.0.11.

**Before you update:** turn off live tweaks, close Cyanide, restart your device, then install Beta 10 over Beta 9. Install it normally, not in LiveContainer.

**On iOS 17.0 – 18.7.1 or 26.0 – 26.0.1?** Use [Cyanide 1.x](https://github.com/kolbicz/Cyanide/releases/latest) instead. Don't install Beta 10 there: it replaces Cyanide 1.x and only shows you where to get it.

**Don't update to iOS 27.3 or newer.** Apple patched Terminus in this version. Cyanide only runs on iOS 27.0 to 27.2.1.

## New

- **Circle Icons:** makes the app and folder icons on your Home Screen and in the Dock round. A Roundness setting goes from slightly rounder than usual to a full circle. It is a single change, so nothing keeps running, and a respring undoes it. It works with SnowBoard Lite and Cylinder. Full circles are confirmed on the iPhone 17 Pro Max with 27.0.1. The Roundness setting isn't confirmed on a device yet.
- **Almost every iPad:** over 270 more combinations of device and iOS build can try Experimental mode. See [Supported devices](#supported-devices).
- **iPad Pro 13-inch, M5 (`iPad17,3`) on 27.0 beta 4 (`24A5390f`)** is supported. The contributor who added it confirmed Cylinder and the Performance HUD there ([#357](https://github.com/kolbicz/Cyanide-terminus/pull/357)).
- **Packages** lists your installed tweaks at the top ([#328](https://github.com/kolbicz/Cyanide-terminus/issues/328), [#362](https://github.com/kolbicz/Cyanide-terminus/issues/362)).
- **App Decrypt** has a search field ([#344](https://github.com/kolbicz/Cyanide-terminus/pull/344)).

## Removed

**Six live tweaks are gone:** StatBar, NSBar, NiceBar Lite, Axon Lite, Gravity Lite and Dynamic Stage Lite. They only worked while Cyanide stayed open in the background, used more battery, and could freeze or restart the device. If one of them was on, Beta 10 turns it off.

[jinsb](https://github.com/34306/jinsb) by 34306 is a separate app made for this kind of tweak on iOS 27. Its NetHUD shows the network speed like NSBar, and MilkyWay opens apps in floating windows like Dynamic Stage Lite. It has nothing like StatBar, Axon Lite or Gravity Lite, and it doesn't work in LiveContainer. It isn't part of Cyanide, so please report problems with it there.

**If you use both:** Cyanide can't connect to the Home Screen while jinsb is connected, or after jinsb was. Close jinsb, respring, then run Cyanide. If you forget, Cyanide tells you what to do. The respring also ends jinsb's tweaks, so start jinsb again afterwards. Not tested on a device yet.

All other tweaks stay. LiveWP, FastLockX Lite and Cylinder keep working after you close Cyanide.

## Changed

- **SnowBoard Lite** is no longer a live tweak. It sets the icons once, on all Home Screen pages, in the Dock, in folders and in the App Library, and you can close Cyanide afterwards. This should also end the stutter while swiping between pages ([#323](https://github.com/kolbicz/Cyanide-terminus/issues/323)). To theme apps you install later, apply your tweaks again. Clock's hands don't move while it is themed. Search, Settings and notifications keep the usual icons.
- **iPhone 11 models, iPhone SE (2nd generation) and iPad 9:** SnowBoard Lite is shown again, because it no longer has to keep running. Not confirmed there yet.
- **More than one run per launch:** Cyanide can connect to the Home Screen again without being closed first ([#358](https://github.com/kolbicz/Cyanide-terminus/pull/358)). Confirmed on the iPhone 17 Pro Max with 27.0.1 and 27.2, and on the iPad Pro 13-inch (M5) with 27.0 beta 4. If Cyanide still asks you to close and reopen it, do that.
- **Leaving Cyanide while it disconnects:** it now waits until iOS has finished moving the app to the background, and tells you to stay until it's done. This should prevent restarts like one seen on an iPad Air 5. Not confirmed yet.

## Fixed

- **iPad Dock:** SBCustomizer could make the Dock icons tiny. Applying it again also repairs a Dock that an earlier beta changed. Confirmed on the iPad Air 5 with 27.0.1.
- **Powercuff** can be applied while Home Screen tweaks are turned on ([#349](https://github.com/kolbicz/Cyanide-terminus/issues/349)). Before, it never started.
- **FastLockX Lite** no longer closes Notification Center when you pull it down on an unlocked device ([#320](https://github.com/kolbicz/Cyanide-terminus/issues/320)). Confirmed on the iPhone 15 Pro Max with 27.0.1.
- **Hide Dock Background** works on both screens of the iPhone Duo ([#180](https://github.com/kolbicz/Cyanide-terminus/issues/180)). Confirmed there with 27.2.1.
- **Cylinder** now fits its effects to the two pages on the iPhone Duo's inner screen ([#305](https://github.com/kolbicz/Cyanide-terminus/issues/305)), and pauses while you edit the Home Screen. Not confirmed on a device yet.
- **App Icon:** the menu in Settings opens again. It was placed outside the visible screen ([#324](https://github.com/kolbicz/Cyanide-terminus/issues/324)).
- **LiveContainer:** Drag Coefficient and Locked App Previews could fail because LiveContainer replaces a system function they need. They now have a second way. Not confirmed on a device yet.
- **Tendies Wallpapers:** Cyanide has a second way to find PosterBoard's data folder ([#299](https://github.com/kolbicz/Cyanide-terminus/issues/299)). The cause of that error isn't known yet, so please send your log if you still see it.
- **Font Overwrite** keeps the colors of color fonts ([#370](https://github.com/kolbicz/Cyanide-terminus/pull/370)).
- **SnowBoard Lite** also themes sideloaded copies of apps.
- **M1 iPads and iPads with a lot of memory:** two problems that could stop a run or restart the iPad should be fixed ([#304](https://github.com/kolbicz/Cyanide-terminus/issues/304)). Not confirmed with this beta yet.
- **iOS 27.0 betas:** Cyanide should get further on builds where it stopped before getting kernel access, such as `24A5355q`, `24A5370h` and `24A5380h` ([#147](https://github.com/kolbicz/Cyanide-terminus/issues/147), [#212](https://github.com/kolbicz/Cyanide-terminus/issues/212), [#334](https://github.com/kolbicz/Cyanide-terminus/issues/334)). Not confirmed on a device yet.
- **iPhone 11 models, iPhone SE (2nd generation) and iPad 9 on 27.0 and 27.0.1:** there is a new way to get kernel access where runs stopped before ([#53](https://github.com/kolbicz/Cyanide-terminus/issues/53)). Not confirmed on a device yet, so please send your log.
- **Unsupported combinations:** if Cyanide has no confirmed way in for your model and build, it now says so instead of telling you to try again.

## Supported devices

Both the model and the exact iOS build must match. The [support matrix](https://github.com/kolbicz/Cyanide-terminus/blob/main/SUPPORT-MATRIX.md) lists every device and build. Any combination not shown there as Supported or Experimental can't run tweaks.

**New in Experimental mode.** The values come from Apple's own system files, but almost nobody has run Cyanide on these devices and builds yet. A run may fail or restart the device.

| Device | iOS |
| --- | --- |
| Every iPad that runs iOS 27, Wi-Fi and cellular, except those listed below | 27.0 RC (`24A435`), 27.0 (`24A437`), 27.0.1 (`24A446`), 27.2 RC (`24B115`), 27.2 (`24B119`), 27.2.1 (`24B156`) |
| iPad mini, A20 Pro (`iPad19,1`, `iPad19,2`) | 27.2 (`24B8120`), 27.2.1 (`24B8156`) |
| Every iPhone from iPhone 11 to iPhone 18 Pro Max, except iPhone Duo | 27.2 RC (`24B115`) |

**Factory builds:** iPhone 18 Pro models that came with `24A427` or `24A8428` are now treated like 27.0.1 (`24A446`), because they report the same kernel version. Not confirmed on a device yet.

**Only kernel access and file tools:** the iOS 27 betas on iPhone. Tweaks stay off there. The iPad Pro 13-inch (M5) on `24A5390f` is the exception.

**Not supported:**

- iPad Pro 11-inch (2nd generation) and 12.9-inch (4th generation), both A12Z
- iPad Pro 11-inch, M2, Wi-Fi (`iPad14,3`) on 27.2.1 (`24B156`), where Cyanide restarts the iPad ([#107](https://github.com/kolbicz/Cyanide-terminus/issues/107))
- iPhone 11 Pro, 11 Pro Max and SE (2nd generation) on 27.0 RC (`24A435`)
- iPad mini, A20 Pro, on its factory build `24A7427`
- iOS 27.3 or later, including its betas

## Known problems

- **QuickLoader and repo scripts with timers** need Cyanide open in the background. Turn them off before you close it. LiveWP, QuickLoader and repo scripts are off on iOS betas and on the iPhone 13 Pro with 27.0.1.
- **Circle Icons:** if Clock gets its usual shape back, run Cyanide again. This beta should prevent it, but it hasn't been used for long yet.
- **Don't close or leave Cyanide during a run, a respring or while a tool is working.** Wait for the result first. In LiveContainer, closing it can restart your iPhone even after a run ([#142](https://github.com/kolbicz/Cyanide-terminus/issues/142)).
- **iPhone 14 Pro and 14 Pro Max:** a run can stop when Cyanide connects to the Home Screen, with "guard exception fields were not monotonic" in the log ([#28](https://github.com/kolbicz/Cyanide-terminus/issues/28), [#317](https://github.com/kolbicz/Cyanide-terminus/issues/317)).
- **iPad Pro 11-inch, M2, Wi-Fi (`iPad14,3`) on 27.0 (`24A437`):** Beta 9 restarted the iPad when it tried to get kernel access ([#378](https://github.com/kolbicz/Cyanide-terminus/issues/378)). It isn't known yet if Beta 10 fixes this.
- **iPhone 11 on 27.2.1:** with Beta 9, one user got kernel access, but no Home Screen tweak would start ([#372](https://github.com/kolbicz/Cyanide-terminus/issues/372)). It isn't known yet if Beta 10 fixes this.
- **LiveWP:** your normal wallpaper can show for a moment in Today View, in folders and when you swipe down in an app ([#367](https://github.com/kolbicz/Cyanide-terminus/issues/367)).
- **iPhone 14 on 27.2.1:** App Switcher Grid leaves the App Switcher empty ([#123](https://github.com/kolbicz/Cyanide-terminus/issues/123)).
- **Not available on iOS 27 yet:** SpringBoard Tools, Location Simulator, and Force Quit in the Process Viewer.
- **Font Overwrite:** if the Home Screen keeps crashing with a new font, force-restart the device. That brings Apple's font back.
- **Powercuff:** apply it on its own. An earlier version hung on an iPhone 16 Pro. If that happens, restart the iPhone.
- **Drag Coefficient:** after you change the value, deactivate and activate the tweak, then run it again.
- **Icons can move after a restart** if you use a larger Home Screen grid or Dock.

## Help us confirm this beta

Reports from iPads in Experimental mode matter most. Start with a single tweak from SBCustomizer, before you try anything else. These need testing too: the iPhone 11 models on 27.0 and 27.0.1, the iOS 27.0 betas, SnowBoard Lite and Circle Icons on other devices, a second run without closing Cyanide, and Cylinder on the iPhone Duo's inner screen. Open an [issue](https://github.com/kolbicz/Cyanide-terminus/issues/new/choose) with your model, build and newest Cyanide log, plus the panic log if it restarted. Check the log for personal details before you post it.

## Credits

Thank you to everyone who sent code or findings for this beta:

- [Dinervc](https://github.com/Dinervc): more than one run per launch, and the iPad Pro (M5) on 27.0 beta 4
- [codyalank](https://github.com/codyalank): the FastLockX Lite fix
- [dabarry06](https://github.com/dabarry06): Hide Dock Background on the iPhone Duo
- [ballermc](https://github.com/ballermc): the search in App Decrypt
- [flyingsquirrel0419](https://github.com/flyingsquirrel0419): color fonts in Font Overwrite
- [katuneko0](https://github.com/katuneko0), [Ammarrrrrrr](https://github.com/Ammarrrrrrr), [0xjohnnydev](https://github.com/0xjohnnydev) and [oenderg](https://github.com/oenderg): the Terminus changes for the iOS 27.0 betas and for iPads
- lara-f2: the approach for the iPhone 11 models on 27.0 and 27.0.1
- [d1y](https://github.com/d1y): the original SnowBoard Lite port
- [Ping-2o](https://github.com/Ping-2o): [ios-offsets-db](https://github.com/Ping-2o/ios-offsets-db), used to check the values for the new devices
- [opa334](https://github.com/opa334): [XPF](https://github.com/opa334/XPF), used to find them

Thank you also to everyone who tested Beta 9 and sent logs.

The kernel access comes from [Terminus](https://github.com/Revealer-team/Terminus) by the Revealer team. Everyone else is credited in the [Beta 9](https://github.com/kolbicz/Cyanide-terminus/releases/tag/beta-9), [Beta 8](https://github.com/kolbicz/Cyanide-terminus/releases/tag/beta-8), [Beta 7](https://github.com/kolbicz/Cyanide-terminus/releases/tag/beta-7), [Beta 6](https://github.com/kolbicz/Cyanide-terminus/releases/tag/beta-6) and [Beta 5](https://github.com/kolbicz/Cyanide-terminus/releases/tag/beta-5) notes. Cyanide's Terminus code is under GPL-3.0 and the rest is under AGPL-3.0. You can read both licenses in the app under Settings → About → Licenses.
