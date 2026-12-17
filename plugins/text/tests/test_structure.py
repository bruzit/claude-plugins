import pathlib
import subprocess
import sys
import tempfile
import unittest

SCRIPT = pathlib.Path(__file__).resolve().parents[1] / "skills" / "optim" / "scripts" / "structure"


class Structure(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.dir = pathlib.Path(directory.name)

    def check(self, output, source=None, fmt=None):
        (self.dir / "out.md").write_text(output, encoding="utf-8")
        args = [sys.executable, str(SCRIPT), str(self.dir / "out.md")]
        if source is not None:
            (self.dir / "src.md").write_text(source, encoding="utf-8")
            args += ["--source", str(self.dir / "src.md")]
        if fmt:
            args += ["--format", fmt]
        result = subprocess.run(args, capture_output=True, text=True, check=False)
        self.assertNotIn("Traceback", result.stderr)
        return result

    def assertPass(self, *args, **kwargs):
        result = self.check(*args, **kwargs)
        self.assertEqual(result.returncode, 0, result.stdout)
        return result

    def assertFail(self, *args, **kwargs):
        result = self.check(*args, **kwargs)
        self.assertEqual(result.returncode, 1, result.stdout)
        return result

    def test_tables(self):
        self.assertFail("| a | b |\n|---|---|\n| 1 |\n")
        self.assertFail("| a | b |\n|---|---|\n| [[x|y]] | 2 |\n", fmt="obsidian")
        self.assertPass("| a | b |\n|---|---|\n| [[x\\|y]] | 2 |\n", fmt="obsidian")

    def test_anchors(self):
        self.assertPass("# Costs\n\nSee [costs](#costs).\n")
        self.assertFail("# Costs\n\nSee [risks](#risks).\n")
        self.assertPass("# Costs\n\n## Costs\n\nSee [second](#costs-1).\n")
        self.assertPass("# Costs\n\nSee [[#Costs]] and [[#Plan#costs|here]].\n", fmt="obsidian")
        self.assertPass('<a id="top"></a>\n\nBack to [top](#top).\n')

    def test_anchors_any_language(self):
        self.assertPass("## Náklady & přínosy\n\n[a](#náklady--přínosy)\n")
        self.assertPass("## Náklady & přínosy\n\n[a](#n%C3%A1klady--p%C5%99%C3%ADnosy)\n")
        self.assertPass("A fact. ^fact1\n\nSee [[#^fact1]].\n", fmt="obsidian")

    def test_footnotes(self):
        self.assertFail("Claim[^1].\n")
        self.assertFail("Claim.\n\n[^1]: Note.\n")
        self.assertFail("Claim[^1].\n\n[^1]: Note.\n[^1]: Again.\n")
        self.assertPass("A guide[^1]: next words.\n\n[^1]: Note.\n")

    def test_inherited(self):
        result = self.assertPass("See [x](#gone).\n", source="See [x](#gone).\n")
        self.assertIn("warning anchor #gone", result.stdout)
        self.assertIn("warnings=1", result.stdout)

    def test_placeholders(self):
        self.assertFail("Budget TBD.\n", source="Budget open.\n")
        self.assertPass("Budget TBD.\n", source="Budget TBD.\n")
        self.assertPass("Run `TODO` here.\n", source="Run it.\n")
        self.assertFail("Intro.\n\n...\n", source="Intro.\n")

    def test_formats(self):
        self.assertFail("See [[Plan]].\n", source="See the plan.\n")
        self.assertPass("See [[Plan]].\n", source="See [[Plan]].\n")
        self.assertFail("| a | b |\n|---|---|\n| 1 | 2 |\n", fmt="plain")
        self.assertFail("Claim[^1].\n\n[^1]: Note.\n", fmt="plain")

    def test_deep_list(self):
        result = self.assertPass("- a\n  - b\n    - c\n")
        self.assertIn("warning list", result.stdout)

    def test_errors(self):
        result = subprocess.run([sys.executable, str(SCRIPT), str(self.dir / "none.md")],
                                capture_output=True, text=True, check=False)
        self.assertEqual(result.returncode, 2)
        self.assertNotIn("Traceback", result.stderr)


if __name__ == "__main__":
    unittest.main()
