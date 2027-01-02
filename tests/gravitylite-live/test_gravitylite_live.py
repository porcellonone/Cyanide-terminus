#!/usr/bin/env python3
"""Gravity Lite throttles motion and keeps the drag poll off the caller's thread.

The motion callbacks used to send every CoreMotion sample straight to
SpringBoard. PR #295 caps that at 5 Hz, skips unchanged samples, adds
shake-to-restore, and runs the experimental drag poll on the main run loop.
"""
import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
CY = ROOT / "Cyanide"
SETTINGS = (CY / "SettingsViewController.m").read_text()
GRAVITY = (CY / "tweaks/gravitylite.m").read_text()
GRAVITY_H = (CY / "tweaks/gravitylite.h").read_text()


def body(text, signature):
    pos = 0
    while True:
        start = text.find(signature, pos)
        if start < 0:
            raise ValueError(signature)
        brace = text.find("\n{", start)
        semicolon = text.find(";", start)
        if brace >= 0 and (semicolon < 0 or brace < semicolon):
            end = text.index("\n}\n", brace) + len("\n}\n")
            return text[start:end]
        pos = start + len(signature)


class GravityLiteLiveTests(unittest.TestCase):
    def test_sample_forwarding_is_throttled_and_skips_unchanged_tilt(self):
        forward = body(SETTINGS, "static void settings_send_gravity_update(")
        self.assertIn("now - last < 200000ULL", forward)
        self.assertIn("g_gravity_has_last_update", forward)
        self.assertIn("fabs(remainder(angle - lastAngle, 2.0 * M_PI)) < 0.02", forward)
        self.assertIn("fabs(magnitude - lastMagnitude) < 0.05", forward)
        self.assertIn("gravitylite_update_gravity_angle_in_session(angle, magnitude)", forward)

        motion = body(SETTINGS, "static void settings_start_gravity_motion(")
        self.assertEqual(motion.count("settings_send_gravity_update("), 2)
        self.assertNotIn("gravitylite_update_gravity_angle_in_session", motion)
        self.assertIn("shake > 2.0", motion)
        self.assertIn("total > 2.0", motion)
        self.assertEqual(motion.count("gravitylite_stop_in_session()"), 2)
        self.assertIn("g_gravity_last_update_us = 0", motion)
        self.assertIn("g_gravity_has_last_update = NO", motion)

    def test_drag_poll_runs_on_the_main_run_loop_and_is_stopped(self):
        motion = body(SETTINGS, "static void settings_start_gravity_motion(")
        self.assertIn("timerWithTimeInterval:0.1", motion)
        self.assertIn("NSRunLoopCommonModes", motion)
        self.assertIn("gravitylite_poll_drag(", motion)
        self.assertIn("gravitylite_apply_drag_in_session(", motion)
        self.assertIn("settings_invalidate_gravity_drag_timer()", motion)

        stop = body(SETTINGS, "static void settings_stop_gravity_motion(")
        self.assertIn("settings_invalidate_gravity_drag_timer()", stop)
        invalidate = body(SETTINGS, "static void settings_invalidate_gravity_drag_timer(")
        self.assertIn("dispatch_async(dispatch_get_main_queue()", invalidate)
        self.assertIn("[timer invalidate]", invalidate)

    def test_drag_api_is_exported_and_lives_with_the_springboard_state(self):
        for declaration in (
            "bool gravitylite_poll_drag(",
            "void gravitylite_apply_drag_in_session(",
        ):
            self.assertIn(declaration, GRAVITY_H)
            self.assertIn(declaration, GRAVITY)
        self.assertIn("gl_drag_reset_local();", body(GRAVITY, "bool gravitylite_stop_in_session("))
        self.assertIn("UIAttachmentBehavior", GRAVITY)
        self.assertIn("UIPanGestureRecognizer", GRAVITY)
        self.assertIn("dragAttachment", GRAVITY)


class GravityLitePageTests(unittest.TestCase):
    """Behind Cyanide the home screen is 88 % of its size: the page before the
    current one was in the window too, and was the one that got captured."""

    def test_current_page_is_asked_where_ios_27_has_it(self):
        current = body(GRAVITY, "static uint64_t gl_current_root_list_view_ios26_legacy(")
        self.assertIn('gl_root_folder_controller(ctrl, mgr), "currentIconListView"', current)
        self.assertIn('gl_safe_msg(mgr, "currentRootIconList"', current)

    def test_a_page_counts_as_visible_by_its_middle(self):
        visible = body(GRAVITY, "static bool gl_view_has_visible_window_rect(")
        self.assertIn("midX > 0.0 && midX < windowBounds.w", visible)
        # A 440 pt page at 88 %, one page to the left of the current one.
        x, width = -361.0, 387.0
        self.assertGreater(x + width, 1.0)
        self.assertLess(x + width / 2, 0.0)

    def test_overlay_is_in_the_home_screen_at_real_size(self):
        overlay = body(GRAVITY, "static uint64_t gl_overlay_for_list_view_ios26_legacy(")
        self.assertIn('r_msg2_main(host, "addSubview:", overlay', overlay)
        self.assertNotIn('r_msg2_main(window, "addSubview:"', overlay)
        self.assertIn("fabs(frame.w - listBounds.w) > 0.5", overlay)

    def test_cylinder_animations_are_over_in_the_overlay(self):
        overlay = body(GRAVITY, "static uint64_t gl_overlay_for_list_view_ios26_legacy(")
        self.assertIn('"setTimeOffset:", kGravityLiteRestTime', overlay)
        self.assertIn("kGravityLiteRestTime = 1.0e7", GRAVITY)
        self.assertIn("#define CYL_REST_TIME 1.0e7", (CY / "tweaks/cylinder.m").read_text())


if __name__ == "__main__":
    unittest.main()
