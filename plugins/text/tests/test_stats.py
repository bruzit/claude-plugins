import pathlib
import subprocess
import sys
import tempfile
import unittest

SCRIPT = pathlib.Path(__file__).resolve().parents[1] / "skills" / "optim" / "scripts" / "stats"


class Stats(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.dir = pathlib.Path(directory.name)

    def run_stats(self, *names):
        return subprocess.run([sys.executable, str(SCRIPT), *(str(self.dir / n) for n in names)],
                              capture_output=True, text=True, check=False)

    def test_reduction(self):
        (self.dir / "a.md").write_text("---\ntitle: skipped words\n---\n" + "word " * 98 + "[link](https://example.org/a) 42\n")
        (self.dir / "b.md").write_text("word " * 72 + "note[^1] -- 7\n\n[^1]: <https://example.org/a>\n")
        result = self.run_stats("a.md", "b.md")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.splitlines()[-1], "RESULT stats source_words=100 output_words=74 reduction=26.0%")

    def test_footnote_words_and_minutes(self):
        (self.dir / "a.md").write_text("one two three[^1]\n\n[^1]: Four five, <https://example.org>\n")
        result = self.run_stats("a.md")
        self.assertIn("words=5 footnote_words=2 minutes=0.0", result.stdout)
        self.assertEqual(result.stdout.splitlines()[-1], "RESULT stats source_words=5")

    def test_shape(self):
        (self.dir / "a.md").write_text("# Not counted here\n\nFour words of prose. Six more words\nin this one.\n\n"
                                       "- two words\n  wrapped line\n\n  same item\n\n| a | b |\n|---|---|\n| c | d |\n\n"
                                       "```text\ncode is left out\n```\n\nLast two: words here.\n")
        self.assertIn("words=32 footnote_words=0 minutes=0.1 prose=44% sentence_words=3.3", self.run_stats("a.md").stdout)
        (self.dir / "b.md").write_text("| a | b |\n|---|---|\n| c | d |\n")
        self.assertIn("prose=0% sentence_words=0.0", self.run_stats("b.md").stdout)

    def test_errors(self):
        result = self.run_stats("none.md")
        self.assertEqual(result.returncode, 2)
        self.assertNotIn("Traceback", result.stderr)


if __name__ == "__main__":
    unittest.main()
