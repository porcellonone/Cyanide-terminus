#!/usr/bin/env python3
"""Inner-kernel identity index used for direct kernelcache selection.

Covers:
1. Every device profile carries the XNU/Darwin tokens from its database
   kernel record; 894 of 898 carry a verified inner kernel UUID, while the
   four unpublished alias rows have an empty UUID and are never selected.
2. The generated matcher returns every published candidate that shares the
   running kernel, by kern.uuid or by the (Darwin, XNU) tokens of kern.version.
3. The kernelcache resolver prefers those candidates before its bounded
   fallback.
"""
import json
import pathlib
import subprocess
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
KRW = ROOT / "Cyanide/terminus/sources/krw"
PROFILES = ROOT / "tools/terminus/device_profiles"
sys.path.insert(0, str(ROOT / "tools/terminus"))
import gen_kernel_manifest as gkm  # noqa: E402


HARNESS = r'''
#include <stdio.h>
#include <string.h>
#include "kernel_identity.h"

int main(int argc, char **argv) {
    if (argc != 5) return 2;
    const char *machine = argv[1];
    const char *uuid = strcmp(argv[2], "-") == 0 ? NULL : argv[2];
    const char *darwin = strcmp(argv[3], "-") == 0 ? NULL : argv[3];
    const char *xnu = strcmp(argv[4], "-") == 0 ? NULL : argv[4];
    for (size_t i = 0; i < sizeof(kKRWKernelIdentities) /
                                sizeof(kKRWKernelIdentities[0]); ++i) {
        const KRWKernelIdentity *e = &kKRWKernelIdentities[i];
        if (KRWKernelIdentityMatches(e, machine, uuid, darwin, xnu))
            printf("%s\n", e->build);
    }
    return 0;
}
'''


class KernelIdentityIndexTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        src = pathlib.Path(cls.tmp.name) / "identity.c"
        src.write_text(HARNESS)
        cls.exe = str(pathlib.Path(cls.tmp.name) / "identity")
        subprocess.run([
            "clang", "-w", "-I", str(KRW), str(src), "-o", cls.exe,
        ], check=True)
        cls.rows = gkm.load()

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def matches(self, machine, uuid="-", darwin="-", xnu="-"):
        out = subprocess.run([self.exe, machine, uuid, darwin, xnu],
                             check=True, capture_output=True, text=True).stdout
        return set(out.split())

    def test_profile_identity_coverage(self):
        self.assertEqual(len(self.rows), 898)
        self.assertEqual(sum(1 for r in self.rows if r["xnuVersion"]), 898)
        self.assertEqual(sum(1 for r in self.rows if r["darwinVersion"]), 898)
        self.assertEqual(sum(1 for r in self.rows if r["kernelUUID"]), 894)
        for r in self.rows:
            uuid = r["kernelUUID"]
            self.assertTrue(uuid == "" or len(uuid) == 36, r)
            self.assertRegex(r["darwinVersion"], r"^\d+\.\d+\.\d+$")
            self.assertRegex(r["xnuVersion"], r"^\d+(?:\.\d+)*(?:~[a-z0-9]+)?$")
        aliases = {(r["machine"], r["build"]) for r in self.rows
                   if not r["kernelUUID"]}
        self.assertEqual(aliases, {
            ("iPhone19,2", "24A435"), ("iPhone19,3", "24A435"),
            ("iPhone19,7", "24A435"), ("iPhone19,4", "24A94232"),
        })

    def test_full_catalog_covers_reported_unpatched_builds(self):
        rows = gkm.load_identity(self.rows)
        by = {(r["machine"], r["build"]): r for r in rows}
        self.assertEqual(len(rows), 1552)
        self.assertEqual(sum(1 for r in rows if r["kernelUUID"]), 1542)
        self.assertEqual(sum(1 for r in rows if r["xnuVersion"]), 1552)
        for r in self.rows:
            self.assertIn((r["machine"], r["build"]), by)
        # Reported iPad beta builds that were absent from the profile identity
        # table are now present through the full catalog.
        for machine, build in (
                ("iPad13,16", "24A5430a"), ("iPad13,6", "24A5355q"),
                ("iPad14,3", "24A5380h"), ("iPad14,8", "24A5370h"),
                ("iPad14,8", "24B5110a"), ("iPad15,7", "24B5099f"),
                ("iPad16,4", "24A5370h")):
            e = by[(machine, build)]
            self.assertTrue(e["kernelUUID"], (machine, build))
            found = self.matches(machine, darwin=e["darwinVersion"],
                                 xnu=e["xnuVersion"])
            self.assertIn(build, found, (machine, build, found))
        # The one reported 27.0 build absent from the offsets database.
        self.assertNotIn(("iPad19,2", "24A7427"), by)

    def test_catalog_identity_survives_empty_profile_rows(self):
        # A candidate profile can be imported before its identity fields are
        # filled. Its empty values must not erase the catalog row that
        # kernelcache selection relies on.
        empty = {"machine": "iPad15,3", "build": "24A5390f",
                 "kernelUUID": "", "darwinVersion": "", "xnuVersion": ""}
        by = {(r["machine"], r["build"]): r
              for r in gkm.load_identity(self.rows + [empty])}
        entry = by[("iPad15,3", "24A5390f")]
        self.assertEqual(entry["kernelUUID"],
                         "1A040488-8215-3A6D-BBDF-E1D981010216")
        self.assertEqual(entry["xnuVersion"], "13432.0.94.502.2~2")

    def test_version_matching_returns_all_published_candidates(self):
        self.assertEqual(
            self.matches("iPhone12,3", darwin="27.0.0",
                         xnu="13432.2.10~2"),
            {"24A435", "24A437", "24A446"})
        self.assertEqual(
            self.matches("iPhone18,2", darwin="27.0.0",
                         xnu="13432.2.10~2"),
            {"24A435", "24A437", "24A446"})
        self.assertEqual(
            self.matches("iPhone19,2", darwin="27.0.0",
                         xnu="13432.2.10~2"),
            {"24A437", "24A446"})
        self.assertEqual(self.matches("iPhone19,2", darwin="27.0.0",
                                      xnu="99999.0.0~1"), set())

    def test_unverified_alias_is_never_selected(self):
        # iPhone19,2 24A435 has an empty UUID (no public firmware); only
        # its verified 24A437/24A446 siblings may be returned.
        self.assertNotIn("24A435", self.matches(
            "iPhone19,2", darwin="27.0.0", xnu="13432.2.10~2"))
        self.assertNotIn("24A94232", self.matches(
            "iPhone19,4", darwin="27.1.0", xnu="13432.2.10~176"))

    def test_uuid_matching(self):
        self.assertEqual(
            self.matches("iPhone18,2",
                         uuid="A5A62616-FA9C-337E-9C97-41BB2D427C63"),
            {"24A435", "24A437", "24A446"})
        # A readable UUID is authoritative: a version-only pair does not
        # override it.
        self.assertEqual(
            self.matches("iPhone18,2",
                         uuid="00000000-0000-0000-0000-000000000000",
                         darwin="27.0.0", xnu="13432.2.10~2"), set())

    def test_generated_table_and_source_wiring(self):
        subprocess.run([sys.executable, str(ROOT / "tools/terminus/gen_kernel_manifest.py"),
                        "--check"], cwd=ROOT, check=True)
        krw = (KRW / "krw.m").read_text()
        self.assertIn('#import "kernel_identity.h"', krw)
        self.assertIn("KRWRunningKernelIdentity(", krw)
        self.assertIn("KRWKernelIdentityMatches(", krw)
        self.assertIn("KASLR KERNELCACHE identity lookup:", krw)
        prep_start = krw.index("- (BOOL)prepareKernelcacheToURL:(NSURL *)url")
        prep_end = krw.index("- (void)storeSlide:", prep_start)
        prep = krw[prep_start:prep_end]
        self.assertLess(prep.index("identityCandidates"),
                        prep.index("KASLR KERNELCACHE fallback"))
        self.assertIn("[self prepareKernelcacheToURL:cacheURL", krw)


if __name__ == "__main__":
    unittest.main()
