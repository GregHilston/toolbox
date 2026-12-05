"""delayed-rev.py picks the newest branch commit past the age cutoff."""
from __future__ import annotations

import importlib.util
import unittest
from datetime import datetime, timezone
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "nixos" / "scripts" / "delayed-rev.py"
spec = importlib.util.spec_from_file_location("delayed_rev", SCRIPT)
dr = importlib.util.module_from_spec(spec)
spec.loader.exec_module(dr)


class DelayedRev(unittest.TestCase):
    def test_cutoff_is_days_before_now(self):
        now = datetime(2026, 12, 5, 12, 30, 15, tzinfo=timezone.utc)
        self.assertEqual(dr.cutoff(now, 3), "2026-12-02T12:30:15Z")

    def test_pick_takes_first_commit(self):
        api = [{"sha": "abc", "commit": {"committer": {"date": "2026-12-01T01:18:00Z"}}}]
        self.assertEqual(dr.pick(api), ("abc", "2026-12-01T01:18:00Z"))

    def test_pick_exits_when_nothing_is_old_enough(self):
        with self.assertRaises(SystemExit):
            dr.pick([])


if __name__ == "__main__":
    unittest.main()
