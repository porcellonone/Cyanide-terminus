# Cyanide Terminus — Beta 11

> ⚠️ **Still an early beta.** On iOS 27, a tweak run can crash or restart your device. Most tweaks last until the next respring or reboot, but tools that change files or settings, such as Block Updates, Supervision and MobileGestalt, stay on until you undo them. Back up anything important first.

Beta 11 can bring your icons back when a respring or restart has moved them. The new Disable Today View tweak removes the widgets page on the left, the iPad Dock and Hide Page Dots have new options, and Cylinder works on both screens of the iPhone Duo.

The app shows this beta as version 2.0.13. Beta 10 was 2.0.12.

**Before you update:** close Cyanide, restart your device, then install Beta 11 over Beta 10. Install it normally, not in LiveContainer. Your settings stay. If you skip the restart, respring once after the update, otherwise Double-Tap to Lock can't be changed or removed.

**On iOS 17.0 – 18.7.1 or 26.0 – 26.0.1?** Use [Cyanide 1.x](https://github.com/kolbicz/Cyanide/releases/latest) instead. Don't install Beta 11 there: it replaces Cyanide 1.x and only shows you where to get it.

**Don't update to iOS 27.3 or newer.** Apple patched Terminus in this version. Cyanide only runs on iOS 27.0 to 27.2.1.

## New

- **Icon Layout Backup:** saves where your icons are, including pages, folders, widgets and the Dock. After one run it saves again each time you open an app or lock the device, even with Cyanide closed. If your icons have moved after a respring or restart, run Cyanide before you apply anything else. It asks whether to restore the saved layout or keep the current one. The layout from before a restore is kept too, so you can go back. Saving stops with a respring or restart and starts again with the next run. Restoring is confirmed on the iPhone 17 Pro Max with 27.0.1.
- **iPad Dock** has options: show 1 to 8 recent apps, or turn the recent apps or the App Library button off. This is for the iPad Dock tweak on iPhones and doesn't change the Dock of an iPad. Not confirmed on a device yet.
- **Hide Page Dots** can keep the empty slider on screen, so you can see where it is and don't tap it by accident. The option is off at first. Confirmed on the iPhone 17 Pro Max with 27.0.1.
- **Disable Today View:** removes the page with widgets to the left of your first Home Screen page. Your widgets are kept, and the Lock Screen isn't changed. Turn it off or respring to bring the page back. If the Today View slides over the Home Screen on your device instead of being a page, Cyanide can't remove it and says so. From [#394](https://github.com/kolbicz/Cyanide-terminus/pull/394). Confirmed on the iPhone 17 Pro Max with 27.0.1, also together with Cylinder.
- **Hotspot TTL / Hop Limit** (experimental, in Settings): sets the default IPv4 TTL and IPv6 hop limit of the iPhone's own traffic to 63, or back to 64. It doesn't change traffic from devices that use your hotspot, and it doesn't lift any limits of your plan. Launch Options can set 63 with every run; that is off at first. If Cyanide can't find both values on your iOS build, it changes nothing. A restart brings the usual values back. From [#342](https://github.com/kolbicz/Cyanide-terminus/pull/342). This version of it isn't confirmed on a device yet.

## Removed

- **Arrange Pages** in SBCustomizer, which filled each page with a fixed number of icons. It was only there because Cyanide couldn't restore your icon layout. Icon Layout Backup now does that.

## Fixed

- **Cylinder:** an icon you moved to another page now gets the effect too. Confirmed on the iPhone 17 Pro Max with 27.0.1.
- **Cylinder on the iPhone Duo:** the effects now work on the inner screen, however many pages you have, and both halves move with every swipe ([#305](https://github.com/kolbicz/Cyanide-terminus/issues/305), [#393](https://github.com/kolbicz/Cyanide-terminus/pull/393)). For both orientations, turn the open phone once after you apply Cylinder, while Cyanide is still connected. The contributor confirmed this on an iPhone Duo with 27.2.1.
- **SBCustomizer on the iPhone Duo:** the Home Screen grid now applies to both screens, not just the outer one ([#158](https://github.com/kolbicz/Cyanide-terminus/issues/158), [#405](https://github.com/kolbicz/Cyanide-terminus/pull/405)). We couldn't test this ourselves.
- **The bar with your pending changes** was missing in portrait when Cyanide ran with the older iOS design, which some signing tools turn on ([#331](https://github.com/kolbicz/Cyanide-terminus/issues/331)). Tested in the iPhone SE simulator.

## Supported devices

The same as in Beta 10. Both the model and the exact iOS build must match. The [support matrix](https://github.com/kolbicz/Cyanide-terminus/blob/main/SUPPORT-MATRIX.md) lists every device and build. Any combination not shown there as Supported or Experimental can't run tweaks. In Experimental mode, a run may fail or restart the device.

## Known problems

- **iPhone 13 on 27.2.1:** a second run without closing Cyanide can hang at "Opening Duo SpringBoard session" ([#399](https://github.com/kolbicz/Cyanide-terminus/issues/399)).
- **Tendies Wallpapers** may not show up after you apply them ([#299](https://github.com/kolbicz/Cyanide-terminus/issues/299)).
- **iPhone 14 Pro and 14 Pro Max:** a run can stop when Cyanide connects to the Home Screen, with "guard exception fields were not monotonic" in the log ([#28](https://github.com/kolbicz/Cyanide-terminus/issues/28), [#317](https://github.com/kolbicz/Cyanide-terminus/issues/317)). Restart the iPhone and try again.
- **iPad Pro 11-inch, M2, Wi-Fi (`iPad14,3`) on 27.0 (`24A437`):** Cyanide can restart the iPad when it tries to get kernel access ([#378](https://github.com/kolbicz/Cyanide-terminus/issues/378)). Please don't run it there for now.
- **iPhone 11 on 27.2.1:** one user got kernel access with Beta 9, but no Home Screen tweak would start ([#372](https://github.com/kolbicz/Cyanide-terminus/issues/372)).
- **iPhone 14 on 27.2.1:** App Switcher Grid leaves the App Switcher empty ([#123](https://github.com/kolbicz/Cyanide-terminus/issues/123)).
- **Don't close or leave Cyanide during a run, a respring or while a tool is working.** Wait for the result first. In LiveContainer, closing it can restart your iPhone even after a run ([#142](https://github.com/kolbicz/Cyanide-terminus/issues/142)).
- **jinsb:** Cyanide can't connect to the Home Screen while jinsb is connected, or after it was. Close jinsb, respring, then run Cyanide.
- **QuickLoader and repo scripts with timers** need Cyanide open in the background. Turn them off before you close it. LiveWP, QuickLoader and repo scripts are off on iOS betas and on the iPhone 13 Pro with 27.0.1.
- **LiveWP:** your normal wallpaper can show for a moment in Today View, in folders and when you swipe down in an app ([#367](https://github.com/kolbicz/Cyanide-terminus/issues/367)).
- **Circle Icons:** if Clock gets its usual shape back, run Cyanide again.
- **Not available on iOS 27 yet:** SpringBoard Tools, Location Simulator, and Force Quit in the Process Viewer.
- **Font Overwrite:** if the Home Screen keeps crashing with a new font, force-restart the device. That brings Apple's font back.
- **Powercuff:** apply it on its own. An earlier version hung on an iPhone 16 Pro. If that happens, restart the iPhone.
- **Drag Coefficient:** after you change the value, deactivate and activate the tweak, then run it again.

## Help us confirm this beta

These need testing most: the iPad Dock options, Hotspot TTL / Hop Limit, Icon Layout Backup on other devices, and Cylinder and the Home Screen grid on the iPhone Duo. Reports from iPads in Experimental mode still help a lot; start there with a single tweak from SBCustomizer. Open an [issue](https://github.com/kolbicz/Cyanide-terminus/issues/new/choose) with your model, build and newest Cyanide log, plus the panic log if it restarted. Check the log for personal details before you post it.

## Credits

Thank you to everyone who sent code or findings for this beta:

- [ossieandco](https://github.com/ossieandco): Cylinder and the Home Screen grid on the iPhone Duo
- [LoveRecompWithAI](https://github.com/LoveRecompWithAI): Disable Today View
- [alnandr](https://github.com/alnandr): Hotspot TTL / Hop Limit
- [KilIswitch](https://github.com/KilIswitch): the tests of Cylinder on the iPhone Duo with Beta 10

Thank you also to everyone who tested Beta 10 and sent logs.

The kernel access comes from [Terminus](https://github.com/Revealer-team/Terminus) by the Revealer team. Everyone else is credited in the [Beta 10](https://github.com/kolbicz/Cyanide-terminus/releases/tag/beta-10), [Beta 9](https://github.com/kolbicz/Cyanide-terminus/releases/tag/beta-9), [Beta 8](https://github.com/kolbicz/Cyanide-terminus/releases/tag/beta-8), [Beta 7](https://github.com/kolbicz/Cyanide-terminus/releases/tag/beta-7), [Beta 6](https://github.com/kolbicz/Cyanide-terminus/releases/tag/beta-6) and [Beta 5](https://github.com/kolbicz/Cyanide-terminus/releases/tag/beta-5) notes. Cyanide's Terminus code is under GPL-3.0 and the rest is under AGPL-3.0. You can read both licenses in the app under Settings → About → Licenses.
