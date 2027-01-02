#!/usr/bin/env python3
"""Icon Layout Backup: never saves over a layout nobody was asked about, and
restores before anything a rebuilt home screen would lose."""
import plistlib
import re
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2] / "Cyanide"
TWEAK = (ROOT / "tweaks/icon_layout_backup.m").read_text()
SETTINGS = (ROOT / "SettingsViewController.m").read_text()
QUEUE = (ROOT / "installer/PackageQueue.m").read_text()
FILES = (ROOT / "tweaks/icon_layout_file.m").read_text()
CATALOG = (ROOT / "installer/PackageCatalog.m").read_text()


def body(name, source):
    start = re.search(r"^[\w ]+[ *]%s\([^;]*?\)\n\{" % name, source, re.M).start()
    return source[start:source.index("\n}\n", start) + 3]


class RestoreTests(unittest.TestCase):
    def test_current_layout_is_kept_before_the_import(self):
        code = body("iconlayout_restore_in_session", TWEAK)
        self.assertLess(code.index("il_unwatch()"), code.index("il_save(model, before)"))
        self.assertLess(code.index("il_save(model, before)"), code.index('"importIconStateFromStore:error:"'))
        failed = code[code.index("il_save(model, before)"):code.index('"importIconStateFromStore:error:"')]
        self.assertIn("return false", failed)

    def test_undo_does_not_overwrite_its_own_file(self):
        code = body("iconlayout_restore_in_session", TWEAK)
        self.assertIn("if (!undo) {\n        uint64_t before = il_store(IL_BEFORE_RESTORE);", code)

    def test_watching_starts_only_after_a_good_save(self):
        code = body("iconlayout_save_and_watch_in_session", TWEAK)
        self.assertIn("saved = unwatched && il_save(", code)
        self.assertIn("watching = saved && il_watch(", code)

    def test_observer_is_kept_alive_while_registered(self):
        watch, unwatch = body("il_watch", TWEAK), body("il_unwatch", TWEAK)
        self.assertLess(watch.index('"setObject:forKey:"'), watch.index('"addObserver:selector:name:object:"'))
        self.assertLess(unwatch.index('"removeObserver:"'), unwatch.index('"removeObjectForKey:"'))
        self.assertIn('if (ok) r_msg2_main(dictionary, "removeObjectForKey:"', unwatch)

    def test_saves_without_a_lock_too(self):
        # Icons moved right before a respring: opening Cyanide has to save them.
        events = TWEAK[TWEAK.index("kILSaveEvents[] = {"):].split("}")[0]
        self.assertIn('"SBLockScreenUIDidLockNotification"', events)
        self.assertIn('"SBFrontmostDisplayChangedNotification"', events)
        self.assertIn("ok && i < sizeof(kILSaveEvents)", body("il_watch", TWEAK))


class RunTests(unittest.TestCase):
    def setUp(self):
        self.run_ = SETTINGS[SETTINGS.index("static void settings_run_actions_internal(BOOL pendingOnly, NSSet<NSString *> *requestedKeys, BOOL freshRequest)\n{"):]

    def test_order(self):
        restore = self.run_.index("settings_restore_icon_layout_locked(d, iconLayoutMode)")
        save = self.run_.index("settings_save_icon_layout_locked(d)")
        for step in ("if (runSpringBoardTweaks) {", "if (runThemer) {", "if (runFloatingDock) {", "if (runSBC) {\n                        settings_progress"):
            self.assertLess(restore, self.run_.index(step), step)
        for step in ("settings_apply_sbc_from_defaults_locked(d)", "settings_apply_layout_extras_from_defaults_locked(d)",
                     "settings_apply_circleicons(d)", "settings_apply_cylinder(d)"):
            self.assertLess(self.run_.index(step), save, step)

    def test_failed_restore_saves_nothing(self):
        tail = self.run_[self.run_.index('"Saving the icon layout"'):]
        self.assertLess(tail.index("if (iconLayoutFailed) {"), tail.index("settings_save_icon_layout_locked(d)"))

    def test_grid_comes_first_and_joins_the_run(self):
        code = body("settings_restore_icon_layout_locked", SETTINGS)
        self.assertLess(code.index("settings_apply_sbc_locked(d, NO)"), code.index("iconlayout_restore_in_session("))
        self.assertIn("if (restoreIconLayout && [d boolForKey:kSettingsSBCEnabled]) runSBC = YES;", self.run_)

    def test_the_queue_asks(self):
        ask = QUEUE.index("settings_ask_icon_layout_then(onlyKeys, ^{")
        self.assertLess(ask, QUEUE.index("settings_run_pending_actions_for_keys(onlyKeys);"))
        self.assertEqual(QUEUE.count("settings_run_pending_actions();"), 1)

    def test_survives_closing_cyanide(self):
        keys = SETTINGS[SETTINGS.index("static NSSet<NSString *> *settings_springboard_oneshot_keys(void)"):]
        self.assertIn("kSettingsIconLayoutBackupEnabled", keys[:keys.index("return keys;")])
        self.assertIn("kSettingsIconLayoutBackupEnabled: @NO", SETTINGS)

    def test_import_is_offered_until_it_is_answered(self):
        ask = body("settings_ask_icon_layout_then", SETTINGS)
        self.assertIn("if (canRestore && mode == SettingsIconLayoutSave) [d setBool:NO forKey:kSettingsIconLayoutImported];", ask)
        self.assertIn("if (imported) add(kIconLayoutRestoreImported", ask)
        restore = body("settings_restore_icon_layout_locked", SETTINGS)
        self.assertIn("if (ok) {", restore)
        self.assertIn("[d setBool:NO forKey:kSettingsIconLayoutImported];", restore[restore.index("if (ok) {"):])

    def test_import_has_a_file_of_its_own(self):
        # SpringBoard writes the saved one again each time an app opens.
        write = body("cy_icon_layout_file_import", FILES)
        self.assertIn("il_file(ICONLAYOUT_IMPORTED)", write)
        self.assertNotIn("ICONLAYOUT_SAVED", write)
        self.assertLess(write.index("cy_icon_layout_data_problem(data)"), write.index("writeToFile:"))

    def test_import_goes_back_into_the_queue(self):
        code = SETTINGS[SETTINGS.index("- (void)importIconLayout:"):]
        code = code[:code.index("\n}\n")]
        self.assertIn("settings_mark_tweak_applied(kSettingsIconLayoutBackupEnabled, NO);", code)

    def test_what_counts_as_a_layout(self):
        good = {"buttonBar": ["a.b"], "iconLists": [["c.d", {"elementType": "widget"},
                {"listType": "folder", "iconLists": [["e.f"], []]}], []]}
        cases = [(good, 1), ({"iconLists": [["a.b"]]}, 1), ({"iconLists": []}, 0), ({"iconLists": [[]]}, 0),
                 ({"buttonBar": ["a.b"]}, 0), ({"iconLists": "x"}, 0), ({"iconLists": [[1]]}, 0),
                 ({"iconLists": [["a"]], "buttonBar": "x"}, 0), ({"iconLists": [[{"iconLists": [[2]]}]]}, 0),
                 (["a.b"], 0)]
        program = """
#import <Foundation/Foundation.h>
#define IL_MAX_BYTES (8u << 20)
%s
%s
int main(int c, char **v) { for (int i = 1; i < c; i++)
    printf("%%d\\n", cy_icon_layout_data_problem([NSData dataWithContentsOfFile:@(v[i])]) == nil); }""" % (
            body("il_count", FILES), body("cy_icon_layout_data_problem", FILES))
        with tempfile.TemporaryDirectory() as tmp:
            tmp = Path(tmp)
            (tmp / "m.m").write_text(program)
            subprocess.run(["clang", "-fobjc-arc", "-framework", "Foundation", tmp / "m.m", "-o", tmp / "m"], check=True)
            files = []
            for i, (layout, _) in enumerate(cases):
                files.append(tmp / f"{i}.plist")
                files[-1].write_bytes(plistlib.dumps(layout, fmt=plistlib.FMT_BINARY if i % 2 else plistlib.FMT_XML))
            files.append(tmp / "text.plist")
            files[-1].write_text("hello")
            out = subprocess.run([tmp / "m", *files], check=True, capture_output=True, text=True).stdout
        self.assertEqual([int(x) for x in out.split()], [ok for _, ok in cases] + [0])

    def test_mode(self):
        enum = re.search(r"typedef NS_ENUM\(NSInteger, SettingsIconLayoutMode\) \{.*?\};", SETTINGS, re.S)[0]
        program = """
#import <Foundation/Foundation.h>
%s
static NSString * const kSettingsIconLayoutSaved = @"saved";
static NSString * const kSettingsIconLayoutBackupEnabled = @"on";
static NSString * const kSettingsIconLayoutImported = @"imported";
static NSInteger g_icon_layout_answer; static BOOL gApplied, gOther;
%s
static BOOL settings_tweak_is_applied(NSString *k) { (void)k; return gApplied; }
static BOOL settings_other_springboard_oneshot_applied(void) { return gOther; }
@interface D : NSObject @property BOOL saved, imported; - (BOOL)boolForKey:(NSString *)k; @end
@implementation D - (BOOL)boolForKey:(NSString *)k { return [k isEqual:@"saved"] ? self.saved : self.imported; } @end
#define NSUserDefaults D
%s
%s
int main(void) {
    D *d = [D new];
    for (int i = 0; i < 80; i++) {
        d.saved = i & 1; gApplied = (i >> 1) & 1; gOther = (i >> 2) & 1; d.imported = (i >> 3) & 1; g_icon_layout_answer = i >> 4;
        printf("%%d %%d %%d %%d %%d %%ld\\n", d.saved, d.imported, gApplied, gOther, i >> 4, (long)settings_icon_layout_mode(d));
    }
}""" % (enum, body("settings_icon_layout_restores", SETTINGS), body("settings_icon_layout_needs_answer", SETTINGS), body("settings_icon_layout_mode", SETTINGS))
        with tempfile.TemporaryDirectory() as tmp:
            source = Path(tmp) / "m.m"
            source.write_text(program)
            subprocess.run(["clang", "-fobjc-arc", "-framework", "Foundation", source, "-o", Path(tmp) / "m"], check=True)
            out = subprocess.run([Path(tmp) / "m"], check=True, capture_output=True, text=True).stdout
        rows = [tuple(map(int, line.split())) for line in out.splitlines()]
        self.assertEqual(len(rows), 80)
        for saved, imported, applied, other, answer, mode in rows:
            if not (saved or imported) or applied:
                expected = 1                       # nothing to lose: save
            elif answer in (2, 3, 4) and other:
                expected = 0                       # too late to restore
            else:
                expected = answer                  # 0: not asked, leave it
            self.assertEqual(mode, expected, (saved, imported, applied, other, answer))


class TextTests(unittest.TestCase):
    def test_every_language_has_the_question(self):
        ask = SETTINGS[SETTINGS.index("void settings_ask_icon_layout_then("):]
        ask = ask[:ask.index("\n}\n")]
        texts = [t for t in re.findall(r'@"([^"]+)"', ask)]
        self.assertGreaterEqual(len(texts), 9)
        start = CATALOG.index("com.cyanide.icon-layout-backup")
        texts += [t.replace("\\n", "\n") for t in
                  re.findall(r'(?:name|Description):@"([^"]+)"', CATALOG[start:start + 2500])[:3]]
        plists = list(ROOT.glob("Localization-*.plist"))
        self.assertEqual(len(plists), 15)
        for plist in plists:
            strings = plistlib.loads(plist.read_bytes())["strings"]
            for text in texts:
                self.assertIn(text, strings, plist.name)


if __name__ == "__main__":
    unittest.main()
