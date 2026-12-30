import importlib.machinery
import importlib.util
import pathlib
import subprocess
import sys
import unittest

SKILL = pathlib.Path(__file__).resolve().parents[1] / "skills" / "price-estimate"
SCRIPT = SKILL / "scripts" / "price"
sys.dont_write_bytecode = True
LOADER = importlib.machinery.SourceFileLoader("price", str(SCRIPT))
price = importlib.util.module_from_spec(importlib.util.spec_from_loader("price", LOADER))
LOADER.exec_module(price)


def run(line):
    return subprocess.run([sys.executable, str(SCRIPT), *line.split()], capture_output=True, text=True, check=False)


class Script(unittest.TestCase):
    def check(self, line, *expected):
        result = run(line)
        self.assertEqual(result.returncode, 0, result.stderr)
        for text in expected:
            self.assertIn(text, result.stdout)


class Cases(Script):
    """The figures of the eval cases."""

    def test_age_adjusted(self):
        self.check("--category business-line --age 2 --new 30000 --ask 16000@1 15000@1 9000@3",
                   "age x0.75", "age x1.33", "usual 10560, rounded 11000", "grade B at best")

    def test_curve_far_from_comparables(self):
        self.check("--category monitor --age 3 --new 7690 --ask 4900 5300 5600 6000 6200",
                   "= 3611", "-27% from the median", "usual 4928, rounded 4900; range 4664-5280", "grade C")

    def test_two_comparables(self):
        self.check("--category monitor --age 3 --new 7690 --ask 5500 5600 --price 5500",
                   "usual 4884", "range 3663-6105", "grade C", "verdict fair, within uncertainty")

    def test_mixed_condition(self):
        self.check("--category console --age 2 --new 12000 --mass --price 7900"
                   " --ask 7900 8200 8400 8600 8900 9300 8900/like-new 9400/like-new 9990/like-new",
                   "usual 7740", "range 7417-8010", "grade B", "verdict fair, within uncertainty")

    def test_overpaid(self):
        self.check("--mass --ask 4900 5200 5400 5900 6400 --price 7500",
                   "usual 4860", "range 4680-5310", "verdict overpaid: premium limit 5310 x 1.10 = 5841")

    def test_curve_only(self):
        self.check("--category consumer-line --age 2 --new 5200", "usual 1755, rounded 1800", "grade C")

    def test_new_goods(self):
        self.check("--offers 3990 --price 4290", "verdict convenience premium: index 1.08")
        self.check("--offers 3329 3399 3466 3590 3699 3894 --price 2490", "too cheap to trust: below 0.85 x 3329 = 2830")

    def test_sell(self):
        self.check("--ask 320 350 380 --sell 1 200 0.5",
                   "usual 287", "listing at most 350", "break-even 400 ", "range 200-600: marginal")
        self.check("--ask 1100 1200 1300 --sell 2 480 0.3", "usual 984", "break-even 3200 ", "range 1600-4800: do not sell singly")
        self.check("--ask 5500 6000 6500 --sell 2 480 0.3", "usual 5280", "range 1600-4800: sell")


class Rules(Script):
    def test_electronics_age_limit(self):
        result = run("--category monitor --age 5 --new 7690")
        self.assertEqual(result.returncode, 1)
        self.assertIn("curve not applicable", result.stdout)
        self.assertIn("grade D", result.stderr)
        self.check("--category monitor --age 5 --new 7690 --forecast", "curve 7690")
        self.check("--category network --age 5 --new 3000", "curve 3000")

    def test_not_close_is_left_out(self):
        self.check("--ask 5000 5100 9000/unopened --condition visibly-worn", "not close: context only", "grade C")
        self.assertEqual(run("--ask 5000/unopened --condition visibly-worn").returncode, 1)

    def test_options(self):
        self.check("--sold 1000 1100 1200", "usual 1100", "grade A at best")
        self.check("--missing 100 --ask 2000f 2000+100f 2100f", "= 1900", "= 2000", "usual 2000")
        self.check("--rate 25 --ask 200 200 200", "ask 5000", "usual 4400")
        self.check("--ask 2000 --buyback 1900", "buyback 1900 is the floor", "usual 1900")
        self.check("--category console --age 3 --new 12000 --ask 1000 1100", "below the category floor 1200")
        self.check("--stale --ask 1000f 1100f 1200f 1300f 1400f", "usual 1150")

    def test_verdicts(self):
        asks = "--ask 1000f 1100f 1200f 1300f 1400f --price "
        for value, expected in (("849", "too cheap"), ("1100", "good deal"), ("1200", "fair: at or below"), ("1300", "fair, within"),
                                ("1430", "fair: gap 130"), ("1430 --hour 100", "convenience premium"), ("1600 --hour 100", "overpaid")):
            with self.subTest(value):
                self.check(asks + value, "verdict " + expected)
        self.check("--offers 1000 --price 1050", "verdict fair: index 1.05")
        self.check("--offers 5000 --price 6000", "verdict overpaid: index 1.20")
        self.check("--ask 5000 --price 7000", "(on weak evidence)")
        self.check("--category monitor --age 3 --new 7690 --price 1000", "verdict fair: at or below usual")

    def test_errors(self):
        for line in ("", "--ask 0", "--ask 5000@2", "--ask 5000/shiny", "--category windows --age 1 --new 9",
                     "--ask 500 --offers 500", "--ask 500 --sell 1 200", "--ask 500 --sell 1 200 0"):
            with self.subTest(line):
                result = run(line)
                self.assertNotEqual(result.returncode, 0)
                self.assertNotIn("Traceback", result.stderr)


class Documented(unittest.TestCase):
    """Constants the script holds itself must equal the text of the skill."""

    def test_haggle_tiers(self):
        tiers = {name: cells[0] for name, cells in price.table("Haggle margin m").items()}
        self.assertEqual(tiers["Under 250 CZK"][0], "0")
        for name, value in (("250–1 499 CZK", price.HAGGLE_LOW), ("1 500 CZK or more", price.HAGGLE_FULL)):
            self.assertEqual(float(tiers[name]), value)
        mass = [value for name, value in tiers.items() if "5+ asks" in name]
        self.assertEqual([float(value) for value in mass], [price.HAGGLE_MASS])
        self.assertEqual((price.HAGGLE_FROM, price.HAGGLE_FULL_FROM), (250, 1500))

    def test_limits(self):
        skill, sell = ((SKILL / name).read_text(encoding="utf-8") for name in ("SKILL.md", "references/sell.md"))
        for text in (f"new below {price.TOO_CHEAP} × attainable", f"range top × {price.PREMIUM:.2f}:",
                     f"≤ {price.INDEX_FAIR} fair, ≤ {price.INDEX_PREMIUM} convenience premium",
                     f"at most {price.CLOSE:.0%}".replace("%", " %"), f"by at most {price.CLOSE_B:.0%}".replace("%", " %"),
                     f"more than {price.CURVE_GAP:.0%}".replace("%", " %"), f"at most {price.CURVE_MAX_AGE} years old"):
            self.assertIn(text, skill)
        self.assertIn("own p for h −{:.0%}, default and +{:.0%}".format(1 - price.SELL_H[0], price.SELL_H[2] - 1).replace("%", " %"), sell)

    def test_tables(self):
        categories = price.table("Retention curve")
        for start in price.CURVE_LIMITED:
            self.assertTrue(any(name.startswith(start) for name in categories), start)
        skill = (SKILL / "SKILL.md").read_text(encoding="utf-8")
        words = skill.split("(one of: ")[1].split(")")[0].split(", ")
        self.assertEqual({price.lookup(categories, word) for word in words}, set(categories))
        for word in "unopened, like-new, good, visibly-worn, defective, not-working".split(", "):
            self.assertIn(word, skill)
            price.lookup(price.table("Condition factor"), word)


if __name__ == "__main__":
    unittest.main()
