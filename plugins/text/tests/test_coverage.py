import pathlib
import subprocess
import sys
import tempfile
import unittest

SCRIPT = pathlib.Path(__file__).resolve().parents[1] / "skills" / "optim" / "scripts" / "coverage"


class Coverage(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.dir = pathlib.Path(directory.name)

    def run_coverage(self, source, output, *args, source_bytes=None):
        (self.dir / "report.md").write_bytes(source_bytes or source.encode())
        (self.dir / "report.compact.md").write_text(output, encoding="utf-8")
        result = subprocess.run(
            [sys.executable, str(SCRIPT), str(self.dir / "report.md"), str(self.dir / "report.compact.md"), *args],
            capture_output=True, text=True, check=False,
        )
        self.assertNotIn("Traceback", result.stderr)
        return result

    def assertFinding(self, source, output, status, kind):
        result = self.run_coverage(source, output)
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertRegex(result.stdout, rf"(?m)^{status} {kind} ")

    def test_pass_with_reduced(self):
        result = self.run_coverage("Budget 40 units.\n\nAgain, 40 units.\n\nSo 40 units.\n", "Budget 40 units.\n")
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertIn("reduced number 40 source:3x output:1x", result.stdout)
        self.assertIn("reduced=1", result.stdout.splitlines()[-1])
        self.assertIn("PASS", result.stdout.splitlines()[-1])

    def test_same_content_moved(self):
        source = (
            "Steps:\r\n\r\n```sh\r\nmake build\r\nmake test\r\n```\r\n\r\n"
            'She wrote "the [pilot](https://example.org/pilot) went well overall" in May.\r\n\r\n'
            'See the [guide](https://example.com/guide "Guide for new team members").\r\n\r\n'
            'Read "the [handbook][h] for every new hire" first.\r\n\r\n'
            '[h]: https://example.net/handbook "Handbook of the example team"\r\n'
        )
        output = (
            "- Steps:\n\n  ```sh\n  make build\n  make test\n  ```\n\n"
            'She wrote "the [pilot](https://example.org/pilot) went well overall" in May.\n\n'
            'See the [guide](https://example.com/guide "Guide for new team members").\n\n'
            'Read "the [handbook][h] for every new hire" first.\n\n'
            '[h]: https://example.net/handbook "Handbook of the example team"\n'
        )
        (self.dir / "report.md").write_bytes(b"\xef\xbb\xbf" + source.encode())
        (self.dir / "report.compact.md").write_text(output, encoding="utf-8")
        subprocess.run([sys.executable, str(SCRIPT.with_name("footnotes")), str(self.dir / "report.compact.md"),
                        "--source", str(self.dir / "report.md")], check=True, capture_output=True)
        self.assertEqual((self.dir / "report.compact.md").read_text(encoding="utf-8").count("[^"), 6)
        result = self.run_coverage(source, (self.dir / "report.compact.md").read_text(encoding="utf-8"),
                                   source_bytes=b"\xef\xbb\xbf" + source.encode())
        self.assertEqual(result.returncode, 0, result.stdout)

    def test_section_range(self):
        self.assertFinding("Per §§ 12–15 of the act.\n", "Per § 12 of the act.\n", "missing", "section")

    def test_altered_number(self):
        result = self.run_coverage("We tested 14 of 20 sites.\n", "Tested 15 of 20 sites.\n")
        self.assertEqual(result.returncode, 1)
        self.assertIn("missing number 14 source:1", result.stdout)
        self.assertIn("added number 15 output:1", result.stdout)

    def test_date_changed(self):
        self.assertFinding("Due 2026-12-09.\n", "Due 2026-09-12.\n", "missing", "number")

    def test_number_word(self):
        self.assertEqual(self.run_coverage("We visited three sites.\n", "Visited 3 sites.\n").returncode, 0)

    def test_link_form(self):
        result = self.run_coverage(
            "See [the docs](https://example.org/docs).\n", "See the docs[^1].\n\n[^1]: <https://example.org/docs>\n"
        )
        self.assertEqual(result.returncode, 0, result.stdout)

    def test_losses(self):
        cases = [
            ("url", "Source: https://example.org/a\n", "Source given.\n"),
            ("footnote", "Claim[^a].\n\n[^a]: Measured by the example team.\n", "Claim.\n"),
            ("link", "See [notes](notes.md).\n", "See notes.\n"),
            ("code", "Run `make all`.\n", "Run make.\n"),
            ("quote", 'He said "we will ship it soon".\n', "He said they ship soon.\n"),
            ("section", "Under § 12.\n", "Under the act.\n"),
        ]
        for kind, source, output in cases:
            with self.subTest(kind=kind):
                self.assertFinding(source, output, "missing", kind)

    def test_back_link(self):
        result = self.run_coverage("Plain text.\n", "Compact edition of [source](report.md).\n\nPlain text.\n")
        self.assertEqual(result.returncode, 0, result.stdout)

    def test_hedge_dropped_blind_spot(self):
        self.assertEqual(self.run_coverage("Costs may rise by 4 %.\n", "Costs rise by 4 %.\n").returncode, 0)

    def test_accept(self):
        result = self.run_coverage("We tested 14 sites.\n", "Tested sites.\n", "--accept", "number:14")
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertIn("accepted=1", result.stdout)
        result = self.run_coverage("We tested 14 sites.\n", "Tested sites.\n", "--accept", "number:99")
        self.assertEqual(result.returncode, 2)

    def test_json(self):
        result = self.run_coverage("We tested 14 sites.\n", "Tested sites.\n", "--json")
        self.assertEqual(result.returncode, 1)
        self.assertIn('"result": "FAIL"', result.stdout)

    def test_errors(self):
        result = subprocess.run([sys.executable, str(SCRIPT), str(self.dir / "none.md"), str(self.dir / "none.md")],
                                capture_output=True, text=True, check=False)
        self.assertEqual(result.returncode, 2)
        self.assertNotIn("Traceback", result.stderr)
        result = self.run_coverage("x", "y", source_bytes=b"\xff\xfe broken")
        self.assertEqual(result.returncode, 2)


if __name__ == "__main__":
    unittest.main()
