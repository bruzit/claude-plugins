import os
import pathlib
import subprocess
import sys
import tempfile
import unittest

SCRIPT = pathlib.Path(__file__).resolve().parents[1] / "skills" / "optim" / "scripts" / "footnotes"

CONVERT = """# Plan [home](https://example.org/home)

See [docs](https://example.org/docs) and [docs again](https://example.org/docs).
A [titled link](https://example.com/t "Example title") here.
![logo](https://example.org/logo.png) [![badge](https://example.org/b.svg)](https://example.org/ci)

```
[code](https://example.org/code)
```

Inline `[span](https://example.org/span)` stays.
"""

CONVERTED = """# Plan [home](https://example.org/home)

See docs[^1] and docs again[^1].
A titled link[^2] here.
![logo](https://example.org/logo.png) [![badge](https://example.org/b.svg)](https://example.org/ci)

```
[code](https://example.org/code)
```

Inline `[span](https://example.org/span)` stays.

[^1]: <https://example.org/docs>
[^2]: Example title, <https://example.com/t>
"""


class Footnotes(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.dir = pathlib.Path(directory.name)
        self.source = self.dir / "report.md"
        self.source.write_text("Source.\n")
        self.file = self.dir / "report.compact.md"

    def run_footnotes(self, path=None):
        result = subprocess.run([sys.executable, str(SCRIPT), str(path or self.file), "--source", str(self.source)],
                                capture_output=True, text=True, check=False)
        self.assertNotIn("Traceback", result.stderr)
        return result

    def test_convert(self):
        self.file.write_text(CONVERT)
        result = self.run_footnotes()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.file.read_text(), CONVERTED)
        self.assertEqual(result.stdout.splitlines()[-1], "RESULT footnotes converted=3 labels=2 skipped=6")

    def test_reference_links(self):
        self.file.write_text("Use [the guide][g] and [g][].\n\n[g]: https://example.org/g 'Guide'\n[keep]: https://example.org/k\n")
        self.run_footnotes()
        self.assertEqual(self.file.read_text(),
                         "Use the guide[^1] and g[^1].\n\n[keep]: https://example.org/k\n\n[^1]: Guide, <https://example.org/g>\n")

    def test_existing(self):
        self.file.write_text("Old[^3] and [new](https://example.org/n).\n\n[^3]: Old note.\n")
        self.run_footnotes()
        self.assertEqual(self.file.read_text(),
                         "Old[^3] and new[^4].\n\n[^3]: Old note.\n[^4]: <https://example.org/n>\n")

    def test_again(self):
        self.file.write_text(CONVERT)
        self.run_footnotes()
        result = self.run_footnotes()
        self.assertEqual(self.file.read_text(), CONVERTED)
        self.assertIn("converted=0", result.stdout)
        with self.file.open("a") as file:
            file.write("More [docs](https://example.org/docs).\n")
        self.run_footnotes()
        self.assertIn("More docs[^1].", self.file.read_text())
        self.assertEqual(self.file.read_text().count("[^1]:"), 1)

    def test_file_mode(self):
        self.file.write_text("[a](https://example.org/a)\n")
        os.chmod(self.file, 0o644)
        self.run_footnotes()
        self.assertEqual(os.stat(self.file).st_mode & 0o777, 0o644)

    def test_guard(self):
        self.source.write_text("[a](https://example.org/a)\n")
        link = self.dir / "link.md"
        link.symlink_to(self.source)
        for path in (self.source, link):
            with self.subTest(path=path.name):
                self.assertEqual(self.run_footnotes(path).returncode, 2)
                self.assertEqual(self.source.read_text(), "[a](https://example.org/a)\n")

    def test_errors(self):
        self.file.write_bytes(b"\xff broken")
        self.assertEqual(self.run_footnotes().returncode, 2)


if __name__ == "__main__":
    unittest.main()
