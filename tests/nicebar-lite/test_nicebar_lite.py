#!/usr/bin/env python3
"""NiceBar Lite can clear its pill background and move labels independently."""
import pathlib
import re
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
CY = ROOT / "Cyanide"
SETTINGS = (CY / "SettingsViewController.m").read_text()
HEADER = (CY / "tweaks/nicebarlite.h").read_text()
IMPL = (CY / "tweaks/nicebarlite.m").read_text()


class NiceBarLiteTests(unittest.TestCase):
    def test_background_opacity_is_saved_and_live_applied(self):
        self.assertIn("NiceBarLiteBackgroundOpacity", SETTINGS)
        self.assertIn('@"title": @"Background opacity"', SETTINGS)
        self.assertIn("kSettingsNiceBarLiteBackgroundOpacity: @92", SETTINGS)
        self.assertIn("cfg.backgroundOpacity = (double)opacity / 100.0;", SETTINGS)
        self.assertIn("double backgroundOpacity;", HEADER)
        self.assertIn("[key isEqualToString:kSettingsNiceBarLiteBackgroundOpacity]", SETTINGS)
        self.assertIn("gNBLBackgroundOpacity", IMPL)
        self.assertIn("fmin(kNBLPillBorderAlpha, gNBLBackgroundOpacity)", IMPL)
        self.assertIn("nbl_apply_label_style(gNBLLabels[i], (NiceBarLiteSlot)i)", IMPL)

    def test_each_label_has_its_own_position_offsets(self):
        self.assertIn("double xOffset;", HEADER)
        self.assertIn("double yOffset;", HEADER)
        self.assertIn("x += config.xOffset;", IMPL)
        self.assertIn("y += config.yOffset;", IMPL)
        self.assertIn("kSettingsNiceBarLiteSlotXOffsetPrefix", SETTINGS)
        self.assertIn("kSettingsNiceBarLiteSlotYOffsetPrefix", SETTINGS)
        self.assertIn('@"title": @"Choose Position…"', SETTINGS)
        self.assertIn('@"action": @"nicebar-choose-position"', SETTINGS)
        self.assertIn("presentNiceBarPositionEditorForSlot:", SETTINGS)
        self.assertIn("settings_schedule_live_apply_for_key(xKey);", SETTINGS)
        self.assertIn("UIKeyboardTypeNumbersAndPunctuation", SETTINGS)
        self.assertIn("if (newX < -200) newX = -200;", SETTINGS)

    def test_labels_clear_the_rounded_corners_on_dynamic_island_phones(self):
        def fn(sig):
            i = IMPL.index("\n" + sig + "\n{"); return IMPL[i:IMPL.index("\n}\n", i) + 3]
        types = IMPL[IMPL.index("typedef struct {\n    double x;"):IMPL.index("typedef struct {\n    double top;")]
        consts = "".join(re.findall(r"^static const double kNBL\w+ = [\d.]+;\n", IMPL, re.M))
        body = "".join(map(fn, ("static bool nbl_valid_top_area(double v)",
                                "static double nbl_top_row_y(double topAreaHeight, NiceBarLiteConfig config)",
                                "static double nbl_bottom_row_y(double topAreaHeight, NiceBarLiteConfig config)",
                                "static double nbl_corner_side_margin(double radius)",
                                "static double nbl_side_margin_for_slot(NiceBarLiteSlot slot, NBLLayout layout, NiceBarLiteConfig config)")))
        rect = IMPL[IMPL.index("static NBLRect nbl_rect_for_slot("):]; rect = rect[:rect.index("\n}\n") + 3]
        src = "#include <math.h>\n#include <assert.h>\n#include <stdio.h>\n" + HEADER + types + consts + body + """
static double nbl_width_for_text(NSString *t, NiceBarLiteSlot s, NiceBarLiteSlotConfig c, NBLLayout l, NiceBarLiteConfig f) { return 38; }
""" + rect + """
static NBLRect at(NiceBarLiteSlot s, NBLLayout l) { NiceBarLiteConfig c = {0}; return nbl_rect_for_slot(s, c.slots[0], @"x", l, c); }
int main(void) {
    double phones[][4] = {{393, 852, 59, 55}, {402, 874, 62, 62}, {440, 956, 62, 62}, {420, 912, 68, 62}};
    for (int i = 0; i < 4; i++) {
        NBLLayout l = {phones[i][0], phones[i][1], phones[i][2], phones[i][3]}; double r = l.cornerRadius;
        NBLRect tl = at(NiceBarLiteSlotTopLeft, l), tr = at(NiceBarLiteSlotTopRight, l), bl = at(NiceBarLiteSlotBottomLeft, l), br = at(NiceBarLiteSlotBottomRight, l);
        assert(hypot(r - tl.x, r - tl.y) < r);                                      // inside the rounded corner
        assert(hypot(tr.x + tr.width - (l.screenWidth - r), r - tr.y) < r);
        assert(tl.y == 3 && tl.y + tl.height < 24 && tl.x == bl.x && tr.x == br.x && bl.y > 45);
    }
    NBLLayout notch = {390, 844, 47, 47};                                           // others stay as they were
    assert(at(NiceBarLiteSlotTopLeft, notch).x == 29 && at(NiceBarLiteSlotTopLeft, notch).y == 0 && at(NiceBarLiteSlotBottomLeft, notch).x == 20);
    return 0; }
"""
        with tempfile.TemporaryDirectory() as t:
            t = pathlib.Path(t); (t / "m.m").write_text("#import <Foundation/Foundation.h>\n" + src)
            subprocess.run(["xcrun", "clang", "-Wno-everything", "-framework", "Foundation", t / "m.m", "-o", t / "t"], check=True)
            subprocess.run([t / "t"], check=True)


if __name__ == "__main__":
    unittest.main()
