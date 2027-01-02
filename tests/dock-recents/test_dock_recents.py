#!/usr/bin/env python3
"""The iPad Dock's options: never leave SpringBoard with more apps than its maximum, and
put everything back."""
import plistlib
import re
import subprocess
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1] / "Cyanide"
TWEAK = (ROOT / "tweaks/dock_recents.m").read_text()
SETTINGS = (ROOT / "SettingsViewController.m").read_text()
CATALOG = (ROOT / "installer/PackageCatalog.m").read_text()


class DockTests(unittest.TestCase):
    def test_against_a_stand_in_dock(self):
        with tempfile.TemporaryDirectory() as tmp:
            header = (ROOT / "tweaks/dock_recents.h").read_text()
            code = re.sub(r"^#import .*$", "", header + TWEAK, flags=re.M)
            (Path(tmp) / "dock_recents.inc").write_text("#include <stdbool.h>\n" + code)
            binary = Path(tmp) / "dock"
            subprocess.run(["xcrun", "--sdk", "macosx", "clang", "-fobjc-arc", "-w", "-g", "-fsanitize=address,undefined",
                            "-framework", "Foundation", "-I", tmp, str(HERE / "dock_test.m"), "-o", str(binary)], check=True)
            done = subprocess.run([str(binary)], capture_output=True, text=True, timeout=100)
            self.assertEqual(done.returncode, 0, done.stdout[-1500:] + done.stderr[-3000:])


def body(start):
    code = SETTINGS[SETTINGS.index(start):]
    return code[:code.index("\n}\n")]


class AppTests(unittest.TestCase):
    def test_applied_with_the_ipad_dock(self):
        apply = body("static bool settings_apply_floatingdock(NSUserDefaults *d)\n{")
        # Never changed: the iPad Dock is made as before, and nothing else happens.
        self.assertLess(apply.index("floatingdock_apply_in_session()"),
                        apply.index("if (ok && [d boolForKey:kSettingsDockRecentsTouched])"))
        self.assertEqual(SETTINGS.count("= floatingdock_apply_in_session()"), 1)
        self.assertEqual(SETTINGS.count("= dockrecents_apply_in_session("), 1)
        self.assertEqual(SETTINGS.count("settings_apply_floatingdock(d)"), 3)       # run, switch, options
        change = SETTINGS[SETTINGS.index("    if (settings_key_is_dockrecents(key) || [key isEqualToString:kSettingsFloatingDockDistance]) {"):]
        change = change[:change.index("\n    }\n")]
        self.assertLess(change.index("setBool:YES forKey:kSettingsDockRecentsTouched"),
                        change.index("if (![d boolForKey:kSettingsFloatingDockEnabled]) return;"))
        self.assertNotIn("settings_mark_tweak_applied", change)     # queued again, stays applied: tests/queue-reapply

    def test_put_back_before_the_ipad_dock_goes(self):
        stop = body("static bool settings_stop_floatingdock(void)\n{")
        self.assertLess(stop.index("dockrecents_stop_in_session()"), stop.index("floatingdock_stop_in_session()"))
        self.assertEqual(SETTINGS.count("floatingdock_stop_in_session()"), 1)
        self.assertIn("restoreDockRecents = !floatingDockEnabled && dockrecents_has_state();", SETTINGS)

    def test_no_package_of_its_own(self):
        self.assertNotIn("kSettingsDockRecentsEnabled", SETTINGS + CATALOG)
        self.assertNotIn("dock-recents", CATALOG)
        self.assertIn("floatingDock.settingsSection = kSecFloatingDock;", CATALOG)
        for default in ("Count: @(DOCK_RECENTS_DEFAULT)", "ShowRecents: @YES", "ShowLibrary: @YES"):
            self.assertIn("kSettingsDockRecents" + default, SETTINGS)

    def test_translated(self):
        texts = [re.search(r'SectionFloatingDock\) \{\n\s+return \[CyanideLocalized\(@"([^"]*)"', SETTINGS)[1],
                 "Recent apps", "Show recent apps", "App Library button", "Distance from bottom",
                 "A larger distance moves the Dock up, away from the bottom edge and its round corners."]
        files = sorted(ROOT.glob("Localization-*.plist"))
        self.assertEqual(len(files), 15)
        for path in files:
            flat = path.read_text(encoding="utf-8")
            plistlib.loads(flat.encode())
            for text in texts:
                self.assertIn("<key>%s</key>" % text.replace("&", "&amp;"), flat, path.name)
        package = CATALOG[CATALOG.index("com.cyanide.floatingdock"):]
        text = re.search(r'longDescription:@"((?:[^"\\]|\\.)*)"', package)[1].replace("\\n", "\n")
        chinese = (ROOT / "Localization-zh-Hans.plist").read_text(encoding="utf-8")
        self.assertIn("<key>%s</key>" % text, chinese)


if __name__ == "__main__":
    unittest.main()
