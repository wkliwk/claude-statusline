import json
import os
import sys
import unittest
from datetime import datetime, timezone

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pace

WEEK = pace.WEEK_SECS
RESET = 1_000_000_000.0
START = RESET - WEEK
NOW = 1_800_000_000.0


def week(used):
    return {"used": used, "resets_at": RESET}


def raw(used, now=NOW, five_used=12.0):
    iso = lambda ts: datetime.fromtimestamp(ts, timezone.utc).isoformat()
    return json.dumps({
        "five_hour": {"utilization_precise": five_used, "resets_at": iso(now + 3600)},
        "seven_day": {"utilization_precise": used, "resets_at": iso(now + 31.6667 * 3600)},
    })


class Maths(unittest.TestCase):
    def test_behind(self):
        r = pace.compute(None, week(47.5), START + WEEK * 0.8)
        self.assertEqual(r["state"], "behind")
        self.assertAlmostEqual(r["ideal"], 80.0)
        self.assertAlmostEqual(r["gap"], -32.5)

    def test_on_track(self):
        self.assertEqual(pace.compute(None, week(52), START + WEEK * 0.5)["state"], "on_track")

    def test_ahead(self):
        self.assertEqual(pace.compute(None, week(70), START + WEEK * 0.5)["state"], "ahead")

    def test_rate(self):
        r = pace.compute(None, week(47.5), RESET - 31.6667 * 3600)
        self.assertAlmostEqual(r["per_hour"], 52.5 / 31.6667, places=3)
        self.assertTrue(r["reachable"])

    def test_unreachable_when_too_little_time(self):
        self.assertFalse(pace.compute(None, week(20), RESET - 2 * 3600)["reachable"])

    def test_reset_boundary(self):
        r = pace.compute(None, week(90), RESET)
        self.assertEqual(r["hours_left"], 0)
        self.assertEqual(r["per_hour"], 0)
        self.assertAlmostEqual(r["ideal"], 100.0)

    def test_five_hour_target(self):
        now = RESET - 31.6667 * 3600
        five = {"used": 11.7, "resets_at": now + 2.25 * 3600}
        r = pace.compute(five, week(47.5), now)
        self.assertAlmostEqual(r["five_target_end"], 11.7 + (52.5 / 31.6667 / 12 * 100) * 2.25, places=1)


class Output(unittest.TestCase):
    def test_line(self):
        out = pace.line_mode(raw(47.5), NOW)
        self.assertIn("落後", out)
        self.assertIn("要 1.7%/h", out)
        self.assertIn("5h 目標", out)

    def test_sl_mode_has_markers_then_line(self):
        first, second = pace.sl_mode(raw(47.5), NOW).split("\n")
        five_t, week_t = first.split(" ")
        self.assertEqual(week_t, "81")
        self.assertTrue(24 <= int(five_t) <= 28)
        self.assertIn("落後", second)

    def test_bad_input_prints_nothing(self):
        self.assertEqual(pace.line_mode("not json", NOW), "")
        self.assertEqual(pace.sl_mode("{}", NOW), "")

    def test_expired_week_prints_nothing(self):
        self.assertEqual(pace.line_mode(raw(47.5), NOW + 40 * 3600), "")

    def test_integer_utilization_fallback(self):
        d = json.loads(raw(47.5))
        d["seven_day"] = {"utilization": 48, "resets_at": d["seven_day"]["resets_at"]}
        self.assertIn("落後", pace.line_mode(json.dumps(d), NOW))


if __name__ == "__main__":
    unittest.main()
