#!/usr/bin/env python3
"""App Icon menu, Installed section, Tendies' PosterBoard folder and looking up symbols from inside LiveContainer."""
import pathlib
import plistlib
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
CY = ROOT / "Cyanide"
STORE = "Library/Application Support/PRBPosterExtensionDataStore"


def read(path):
    return (CY / path).read_text(encoding="utf-8")


def function(source, start):
    block = source[source.index(start):]
    return block[:block.index("\n}\n") + 3]


class ScreenTests(unittest.TestCase):
    def test_app_icon_menu_is_next_to_its_row(self):
        block = function(read("SettingsViewController.m"), "- (void)showAppIconPickerFromRow:")
        self.assertIn("rectForRowAtIndexPath:indexPath", block)
        self.assertNotIn("bounds.size.height / 2", block)

    def test_installed_section_is_first_and_not_in_search(self):
        source = read("installer/PackagesViewController.m")
        self.assertIn("![self isSearchActive] && self.installedPackages.count > 0 ? 2 : 1", source)
        self.assertIn("return section == 0 &&", source)
        self.assertEqual(source.count("[self packagesInSection:indexPath.section][indexPath.row]"), 2)


class SymbolTests(unittest.TestCase):
    def test_only_one_place_calls_dlsym_in_springboard(self):
        for path in list((CY / "tweaks").glob("*.m")) + list((CY / "tweaks/experimental").glob("*.m")):
            if path.name not in ("remote_objc.m", "nano_registry.m"):
                self.assertNotIn('"dlsym"', path.read_text(encoding="utf-8"), path.name)

    def test_corefoundation_is_asked_only_if_dlsym_could_not_be_called(self):
        block = function(read("tweaks/remote_objc.m"), "uint64_t r_symbol(")
        self.assertIn("if (asked || !bundleID) return address;", block)
        self.assertLess(block.index("asked || !bundleID"), block.index("CFBundleGetBundleWithIdentifier"))
        self.assertLess(block.index("asked = r_last_call_ok()"), block.index("r_free(string)"))


class TendiesTests(unittest.TestCase):
    def find(self, folders):
        source = read("tweaks/tendies.m")
        with tempfile.TemporaryDirectory() as tmp:
            tmp = pathlib.Path(tmp).resolve()
            root = tmp / "apps"
            root.mkdir()
            for name, (identifier, store) in folders.items():
                (root / name).mkdir()
                if identifier:
                    (root / name / ".com.apple.mobile_container_manager.metadata.plist").write_bytes(
                        plistlib.dumps({"MCMMetadataIdentifier": identifier}))
                if store:
                    (root / name / STORE).mkdir(parents=True)
            code = source[source.index("static NSString * const kTDStore"):]
            code = code[:code.index("// .../PRBPosterExtensionDataStore")]
            code = code.replace("/private/var/mobile/Containers/Data/Application", str(root))
            (tmp / "t.m").write_text(
                "#import <Foundation/Foundation.h>\n"
                'static NSString * const kTDPosterBoardID = @"com.apple.PosterBoard";\n' + code +
                "int main(void) { @autoreleasepool { NSString *c = td_posterboard_container();"
                ' fprintf(stderr, "%s", (c.lastPathComponent ?: @"none").UTF8String); } }\n')
            subprocess.run(["clang", "-fobjc-arc", "-framework", "Foundation", tmp / "t.m", "-o", tmp / "t"], check=True)
            return subprocess.run([tmp / "t"], check=True, capture_output=True, text=True).stderr

    def test_record_wins(self):
        self.assertEqual(self.find({"A": ("com.other", True), "B": ("com.apple.PosterBoard", False)}), "B")

    def test_store_is_enough_when_records_cannot_be_read(self):
        self.assertEqual(self.find({"A": (None, False), "B": (None, True)}), "B")

    def test_none(self):
        self.assertEqual(self.find({"A": ("com.other", False)}), "none")


if __name__ == "__main__":
    unittest.main()
