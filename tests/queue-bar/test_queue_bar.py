#!/usr/bin/env python3
"""The pending-changes bar has to show with the design from before iOS 26 too (issue 331).

With UIDesignRequiresCompatibility, which some signing tools add, UIKit accepts a
UITabAccessory and never shows it.
"""
import pathlib
import unittest

I = pathlib.Path(__file__).resolve().parents[2] / "Cyanide/installer"
TAB, BAR = (I / "MainTabBarController.m").read_text(), (I / "QueuePopupBar.m").read_text()


def fn(text, head):
    i = text.index("\n" + head)
    return text[i:text.index("\n}\n", i)]


class QueueBarTests(unittest.TestCase):
    def test_an_accessory_that_is_not_shown_is_replaced(self):
        check = fn(TAB, "- (void)useOwnPopupBarIfAccessoryIsMissing")
        self.assertLess(check.index("self.popupBar.window"), check.index("[self addOwnPopupBar]"))
        for state in ("self.accessoryWorks", "self.tabBarHidden", "usesSideBar", "hidesBottomBarWhenPushed", "transitionCoordinator"):
            self.assertLess(check.index(state), check.index("[self addOwnPopupBar]"), state)
        self.assertIn("self.popupAccessory = nil;", check)
        for caller in ("- (void)refreshChildInsetsAnimated:", "- (void)viewDidLayoutSubviews"):
            self.assertIn("useOwnPopupBarIfAccessoryIsMissing", fn(TAB, caller))

    def test_the_own_bar_is_placed_on_every_ios(self):
        place = fn(TAB, "- (void)installPopupBarConstraintsIfReady")
        self.assertNotIn("@available", place)
        self.assertIn("self.popupBar.superview != self.view", place)

    def test_the_side_bar_replaces_it_and_keeps_its_room(self):
        self.assertIn("self.popupBar.replaced = side;", TAB)
        self.assertIn("if (self.suppressed || self.replaced)", BAR)
        self.assertIn("UIEdgeInsetsMake(0.0, 0.0, self.popupInset, 0.0)", fn(TAB, "- (void)layoutSideBar"))
        self.assertIn("UIEdgeInsets insets = vc.additionalSafeAreaInsets;", fn(TAB, "- (void)refreshChildInsetsAnimated:"))


if __name__ == "__main__":
    unittest.main()
