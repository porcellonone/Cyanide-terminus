#!/usr/bin/env python3
"""The Home Screen grid has to reach both screens of an iPhone Duo (issue 158).

Each screen has a layout provider of its own, and only the outer one's was changed.
"""
import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
SBC = (ROOT / "Cyanide/tweaks/sbcustomizer.m").read_text()


def body(text, head, end="\n}\n"):
    start = text.index(head)
    return text[start:text.index(end, start) + len(end)]


class DuoHomeGridTests(unittest.TestCase):
    def test_every_other_screens_provider_gets_the_grid(self):
        fn = body(SBC, "static int patch_other_screens_grid(")
        self.assertIn("cyl_find_homes(homes, 8)", fn)
        self.assertIn('"listLayoutProvider"', fn)
        self.assertIn("provider == mainProvider", fn)
        self.assertIn('"SBIconLocationRoot"', fn)
        for setter in ("PortraitColumns", "PortraitRows", "LandscapeColumns", "LandscapeRows"):
            self.assertIn(f'"setNumberOf{setter}:"', fn)
        self.assertIn('"setIconsNeedLayout"', fn)

    def test_a_grid_that_is_the_same_in_landscape_is_not_turned_around(self):
        fn = body(SBC, "static int patch_other_screens_grid(")
        self.assertIn("sameTurned = lCols == pCols && lRows == pRows", fn)
        self.assertIn("sameTurned ? cols : landscapeCols", fn)
        self.assertIn("sameTurned ? rows : landscapeRows", fn)

    def test_a_screen_that_did_not_take_it_is_reported(self):
        fn = body(SBC, "static int patch_other_screens_grid(")
        self.assertIn("return ok ? others : -1;", fn)
        grid = body(SBC, "static bool patch_homescreen_grid(")
        self.assertIn("patch_other_screens_grid(provider,", grid)
        self.assertIn("&& othersOK;", grid)


if __name__ == "__main__":
    unittest.main()
