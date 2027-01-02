#!/usr/bin/env python3
# Copyright (C) 2026 George Barnes (ossieandco), https://github.com/ossieandco
# Part of Cyanide, licensed under AGPL-3.0. See LICENSE.
"""PlsDontCrack moves icons with the hinge of an iPhone Duo and leaves them alone otherwise."""
import pathlib
import re
import subprocess
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
SRC = (ROOT / "Cyanide/tweaks/foldfx.m").read_text()
SETTINGS = (ROOT / "Cyanide/SettingsViewController.m").read_text()


def body(text, signature):
    start = text.index(signature)
    return text[start:text.index("\n}\n", start)]


class FoldEffectsTests(unittest.TestCase):
    @unittest.skipUnless(sys.platform == "darwin", "needs Core Animation")
    def test_effects_start_in_place_and_never_jump(self):
        with tempfile.TemporaryDirectory() as tmp:
            exe = pathlib.Path(tmp, "effects")
            subprocess.run(["xcrun", "--sdk", "macosx", "clang", "-fobjc-arc", "-framework", "Foundation", "-framework", "QuartzCore",
                            str(pathlib.Path(__file__).with_name("effects_test.m")), "-o", str(exe)], check=True, capture_output=True)
            run = subprocess.run([str(exe)], capture_output=True, text=True, timeout=60)
        self.assertEqual(run.returncode, 0, run.stdout)
        self.assertEqual(run.stdout.count("exactly in its place"), 8)

    def test_nothing_runs_while_the_hinge_rests(self):
        install = body(SRC, "static bool fold_install(")
        # Every frame only between `begin` and `end`.
        self.assertEqual(install.count('"setRequiresContinuousUpdates:"'), 2)
        self.assertLess(install.index('"setRequiresContinuousUpdates:", "v@:B", 0, 0'), install.index('"foldShown == 0 AND'))
        self.assertIn('cyl_add_if(b, tick, layer, @"foldOn == 1", "foldStep");', install)
        self.assertIn("cyl_later(b, rest, FOLD_STILL_DELAY)", install)

    def test_ios_own_effect_keeps_the_fade_that_hides_the_change_of_screens(self):
        apple = body(SRC, "static bool fold_set_apple(")
        for part in ("blurEffectEnabled", "perspectiveTransformEnabled", "dimmingEnabled", "seamDimEnabled",
                     "coneDimEnabled", "cylinderDimEnabled"):
            self.assertIn(part, apple)
        self.assertNotIn("fadeToBlackEnabled", apple)
        self.assertIn("fold_set_apple(homes, count, true)", body(SRC, "bool foldfx_stop_in_session("))

    def test_it_runs_after_the_steps_that_move_icons(self):
        run = SETTINGS[SETTINGS.index('"Opening SpringBoard injection channel"'):]
        self.assertLess(run.index('"Adding page effects"'), run.index('"Adding fold effects"'))
        self.assertIn("settings_refit_foldfx(d)", run)

    def test_a_page_clock_never_goes_back_to_before_a_fold(self):
        # An animation SpringBoard starts on a page during a fold would never end then.
        cylinder = (ROOT / "Cyanide/tweaks/cylinder.m").read_text()
        clock = {name: float(re.search(rf"#define {name}\s+([0-9.e]+)", text).group(1))
                 for name, text in (("FOLD_TIME", SRC), ("FOLD_LENGTH", SRC), ("FOLD_REST", SRC), ("CYL_REST_TIME", cylinder))}
        self.assertLess(clock["FOLD_TIME"] + 2 * clock["FOLD_LENGTH"], clock["FOLD_REST"])
        self.assertEqual(clock["FOLD_REST"], clock["CYL_REST_TIME"])

    def test_cylinder_leaves_the_pages_alone_during_a_fold(self):
        cylinder = (ROOT / "Cyanide/tweaks/cylinder.m").read_text()
        self.assertIn('@" AND cylOn != 1 AND foldOn != 1"], "cylStart"', cylinder)
        self.assertIn('fold_add_set(b, step, groups, numbers[0], "speed")', SRC)

    def test_one_run_is_enough_for_both_orientations(self):
        apply = body(SRC, "static bool fold_apply_home(")
        self.assertLess(apply.index("cyl_read_layout("), apply.index("cyl_read_turned("))
        turned = body((ROOT / "Cyanide/tweaks/cylinder.m").read_text(), "static bool cyl_measure_turned(")
        # The real pages stay as they are: their widgets would lose what they show.
        self.assertNotIn("setOrientation:", turned)
        self.assertNotIn("layoutIconsIfNeeded", turned)

    def test_the_notice_is_in_the_source_and_in_the_app(self):
        notice = (ROOT / "Cyanide/NOTICE-PlsDontCrack.txt").read_text()
        words = " ".join(notice[notice.index("Copyright (C)"):].split())
        files = [ROOT / "Cyanide" / name for name in ("tweaks/foldfx.h", "tweaks/foldfx.m", "tweaks/foldfx_effects.h",
                                                      "FoldEffectsViewController.h", "FoldEffectsViewController.m")]
        for path in files + [pathlib.Path(__file__), pathlib.Path(__file__).with_name("effects_test.m")]:
            self.assertIn(words, " ".join(re.sub(r"(?m)^(//|#)", "", path.read_text()).split()), path.name)
        self.assertIn('@"NOTICE-PlsDontCrack.txt"', (ROOT / "Cyanide/docs/LicensesViewController.m").read_text())

    def test_only_phones_that_fold_have_it(self):
        self.assertIn('"iPhone19,4"', body(SRC, "bool foldfx_supported("))
        self.assertIn("if (!foldfx_supported()) map[kSettingsFoldFXEnabled] = kFolds;",
                      (ROOT / "Cyanide/ios27_availability.m").read_text())


if __name__ == "__main__":
    unittest.main()
