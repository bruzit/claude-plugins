import importlib.util
import pathlib
import sys
import unittest

sys.dont_write_bytecode = True
SCRIPTS = pathlib.Path(__file__).resolve().parents[1] / "skills" / "optim" / "scripts"
spec = importlib.util.spec_from_file_location("mdlib", SCRIPTS / "mdlib.py")
mdlib = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mdlib)

NBSP = chr(0xA0)
MINUS = chr(0x2212)


def values(text):
    return sorted(mdlib.numbers(text))


class Numbers(unittest.TestCase):
    def test_separators(self):
        self.assertEqual(mdlib.numbers("1,250 or 1 250 or 1'250"), {"1250": [1, 1, 1]})
        self.assertEqual(mdlib.numbers(f"1,250 or 1{NBSP}250 or 1'250"), {"1250": [1, 1, 1]})

    def test_decimals(self):
        self.assertEqual(values("1 234,5 kg"), ["1234,5"])
        self.assertEqual(values("12,480.50"), ["12480.50"])

    def test_signs_and_ranges(self):
        self.assertEqual(values(f"{MINUS}4 % to 10–20"), ["-4", "10", "20"])
        self.assertEqual(values(f"({MINUS}5, 3)"), ["-5", "3"])

    def test_dates_and_times(self):
        self.assertEqual(values("2026-12-09, 9 Dec 2026"), ["2026", "2026-12-09", "9"])
        self.assertEqual(values("08:30–17:00"), ["08:30", "17:00"])

    def test_identifiers_and_units(self):
        self.assertEqual(values("AB12 v1.2.3 Q3 Č5 12ft"), sorted(["AB12", "v1.2.3", "Q3", "Č5", "12"]))

    def test_not_data(self):
        text = '## 3 Scope\n\n1. first 7\n\nSee [^12] and [r](notes-2025.md) <a id="s3">\n\n```\n99\n```\n\n`42`\n'
        self.assertEqual(values(text), ["7"])

    def test_link_repeats_heading_number(self):
        text = "## 3 Costs\n\n## 4.1. Náklady\n\n## 2027 plan\n\n"
        for link in ("[3 Costs](#3-costs)", "[3. Costs](#3-costs)", "[3](#3-costs)", "[4.1 Náklady](#41-n%C3%A1klady)",
                     "[[#3 Costs|3 Costs]]", "| [[#3 Costs\\|3 Costs]] |", "[[#Report#3 Costs|3]]"):
            with self.subTest(link=link):
                self.assertEqual(values(text + link), ["2027"])
        for link, number in (("[4 Costs](#3-costs)", "4"), ("[3 sites](#costs)", "3"), ("[3 Costs](#3-other)", "3"),
                             ("[3 Costs, 40 items](#3-costs)", "40"), ("[3 Costs](costs.md#3-costs)", "3"),
                             ("[41 Náklady](#41-náklady)", "41"), ("[[#3 Costs|5 Costs]]", "5"), ("[[Plan#3 Costs|3 Costs]]", "3"),
                             ("[3 Costs](#3-costs) for 3 sites", "3")):
            with self.subTest(link=link):
                self.assertEqual(values(text + link), sorted(["2027", number]))

    def test_year_in_heading(self):
        self.assertEqual(values("## 2027 plan"), ["2027"])

    def test_line_start(self):
        self.assertEqual(values("The lease ends in\n2027. The rent"), ["2027"])
        self.assertEqual(values("It opened on\n9. 12. 2026"), ["12", "2026", "9"])
        self.assertEqual(values("1. one\n2. two\n   1. inner\n   2. inner\n3. three"), [])

    def test_after_url(self):
        self.assertEqual(values("(https://example.org/a),7 items"), ["7"])
        self.assertEqual(values("|[a](https://example.org/a)|1,250|"), ["1250"])


class Extractors(unittest.TestCase):
    def test_urls(self):
        text = "[a](https://example.org/x_(y)) <https://example.com/a>, https://example.net/b."
        self.assertEqual(sorted(mdlib.urls(text)), ["https://example.com/a", "https://example.net/b", "https://example.org/x_(y)"])

    def test_urls_outside_code(self):
        self.assertEqual(dict(mdlib.urls("`https://example.org/a`\n```\nhttps://example.org/b\n```\n")), {})

    def test_links(self):
        text = "[a](notes%20one.md) [b](#local) [[Plan#Costs|costs]] [[#Here]] [c](https://example.org)\n\n[d]: ./d.md\n"
        self.assertEqual(sorted(mdlib.links(text)), ["./d.md", "Plan#Costs", "notes one.md"])

    def test_sections(self):
        self.assertEqual(sorted(mdlib.sections("§§ 12–15 and § 3.1")), ["12", "15", "3.1"])

    def test_code(self):
        found = mdlib.code("```sh\n  echo 1\n  echo 2\n```\n\nRun `make all` now.\n")
        self.assertEqual(sorted(found), ["echo 1\necho 2", "make all"])

    def test_quotes(self):
        text = '> He said "this will take about\n> four more weeks" and left.\n\n"Too short here" only.\n'
        self.assertEqual(sorted(mdlib.quotes(text)), ["this will take about four more weeks"])

    def test_footnotes(self):
        refs, defs = mdlib.footnotes("A guide[^1]: next words.\n\n[^1]: First line\n    continued.\n")
        self.assertEqual(refs, [("1", 1)])
        self.assertEqual(defs, [("1", "First line continued.", 3)])

    def test_headings(self):
        found = mdlib.headings("# Costs\n\n## Costs\n\n## Náklady & přínosy\n\n## [Link](a.md) *bold*\n")
        self.assertEqual([h[3] for h in found], ["costs", "costs-1", "náklady--přínosy", "link-bold"])

    def test_tables(self):
        found = mdlib.tables("| a | b |\n|---|---|\n| [[x\\|y]] | `c\\|d` |\n| 1 | 2 | 3 |\n\ntext\n")
        self.assertEqual(found, [(1, [(1, 2), (2, 2), (3, 2), (4, 3)])])


if __name__ == "__main__":
    unittest.main()
