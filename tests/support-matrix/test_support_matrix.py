#!/usr/bin/env python3
"""The support matrix: tester reports, the device finder and the filter page."""
import json, pathlib, re, sys, tempfile, unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/terminus"))
import gen_support_matrix as gsm  # noqa: E402


class SupportMatrix(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.rows = gsm.load()
        with tempfile.TemporaryDirectory() as tmp:
            cls.text = gsm.render(cls.rows, gsm.build_harness(tmp))
        cls.data = gsm.finder_data(cls.rows)
        cls.by_pair = {(m["id"], b["build"]): b for m in cls.data for b in m["builds"]}

    def test_every_report_is_shown_with_its_issue(self):
        for r in json.loads(gsm.REPORTS.read_text()):
            with self.subTest(pair=(r["machine"], r["build"])):
                b = self.by_pair[r["machine"], r["build"]]
                self.assertNotIn("not tested", b["text"])
                self.assertEqual(b["issue"], None if r["source"] == "maintainer" else r["source"])
                self.assertEqual(b["note"], r.get("note", ""))

    def test_results_follow_the_gate(self):
        for r in self.rows:
            if not r["in_range"]:
                continue
            kind = self.by_pair[r["machine"], r["build"]]["kind"]
            with self.subTest(pair=(r["machine"], r["build"])):
                self.assertEqual(kind == "no", r["state"].startswith("Blocked"))
                if kind == "works":
                    # A beta build can turn tweaks on after the live proof in a run.
                    self.assertIn(r["state"], ("Supported", "Experimental", "Beta: file tools"))

    def test_finder_lists_every_pair_once(self):
        finder = self.text.split("## Find your device")[1].split("## All devices by iOS version")[0]
        pairs = [(r["machine"], r["build"]) for r in self.rows if r["in_range"]]
        self.assertEqual(len(re.findall(r"^\| 27\.", finder, re.M)), len(pairs))
        self.assertEqual(finder.count("<details>"), finder.count("</details>"))
        self.assertEqual(set(self.by_pair), set(pairs))

    def test_page_carries_the_same_data(self):
        page = gsm.PAGE.read_text()
        raw = re.search(r"const DATA = (\[.*?\]);\n", page, re.S)[1]
        self.assertNotIn("</", raw)
        self.assertEqual(json.loads(raw), self.data)
        self.assertNotIn("innerHTML", page)
        self.assertNotRegex(page, r'(?:src|href)="(?!https://github\.com/kolbicz/)')


if __name__ == "__main__":
    unittest.main()
