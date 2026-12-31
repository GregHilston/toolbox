"""aerospace-fix-stale-monitor.sh with AeroSpace stubbed, so nothing restarts.

It must restart AeroSpace only while a workspace sits on an unplugged monitor.
"""

from __future__ import annotations

import os
import shutil
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "bin" / "aerospace-fix-stale-monitor.sh"
LAPTOP, DELL = "Built-in Retina Display", "DELL U3225QE"

# $AS_RUNNING exists while AeroSpace runs.
STUBS = {
    "aerospace": """
[ -f "$AS_RUNNING" ] || exit 1
case "$*" in
  "list-monitors --format %{monitor-name}") cat "$AS_LIVE" ;;
  "list-workspaces --all --format %{monitor-name}") cat "$AS_CACHED" ;;
  *) echo "unexpected: $*" >> "$AS_CALLS"; exit 1 ;;
esac""",
    "pgrep": '[ -f "$AS_RUNNING" ]',
    "pkill": 'echo "pkill $*" >> "$AS_CALLS"; [ -n "${AS_WEDGED:-}" ] || rm -f "$AS_RUNNING"',
    "open": 'echo "open $*" >> "$AS_CALLS"; touch "$AS_RUNNING"',
    "sleep": '[ -z "${AS_SETTLES:-}" ] || cp "$AS_LIVE" "$AS_CACHED"',
}


class TestAerospaceFixStaleMonitor(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.tmp)
        stubs = self.tmp / "stubs"
        stubs.mkdir()
        for name, body in STUBS.items():
            (stubs / name).write_text(f"#!/bin/sh\n{body}\n")
            (stubs / name).chmod(0o755)
        self.running = self.tmp / "running"
        self.running.touch()
        self.calls = self.tmp / "calls"
        self.calls.touch()
        self.env = {
            **os.environ,
            "PATH": f"{stubs}:{os.environ['PATH']}",
            "HOME": str(self.tmp),
            "AS_RUNNING": str(self.running),
            "AS_LIVE": str(self.tmp / "live"),
            "AS_CACHED": str(self.tmp / "cached"),
            "AS_CALLS": str(self.calls),
        }

    def run_script(self, live: list[str], cached: list[str], code: int = 0, **extra):
        (self.tmp / "live").write_text("".join(f"{m}\n" for m in live))
        (self.tmp / "cached").write_text("".join(f"{m}\n" for m in cached))
        r = subprocess.run(["bash", str(SCRIPT)], env={**self.env, **extra},
                           capture_output=True, text=True, timeout=60)
        self.assertEqual(r.returncode, code, r.stderr)
        return r, self.calls.read_text()

    def test_a_swapped_monitor_restarts(self):
        r, calls = self.run_script([DELL], [LAPTOP] * 9)
        self.assertEqual(calls, "pkill -x AeroSpace\nopen -g -a AeroSpace\n")
        self.assertIn("stale monitor", r.stdout)

    def test_one_of_two_swapped_restarts(self):
        _, calls = self.run_script([LAPTOP, DELL], [LAPTOP, "PA278CV"])
        self.assertEqual(calls, "pkill -x AeroSpace\nopen -g -a AeroSpace\n")

    def test_matching_monitors_do_nothing(self):
        r, calls = self.run_script([LAPTOP, DELL], [DELL, LAPTOP, DELL])
        self.assertEqual((calls, r.stdout), ("", ""))

    def test_a_monitor_without_workspaces_does_nothing(self):
        _, calls = self.run_script([LAPTOP, DELL], [DELL])
        self.assertEqual(calls, "")

    def test_a_brief_mismatch_does_nothing(self):
        _, calls = self.run_script([DELL], [LAPTOP], AS_SETTLES="1")
        self.assertEqual(calls, "")

    def test_a_deploy_in_progress_does_nothing(self):
        (self.tmp / ".aerospace-windows.json").write_text("[]")
        _, calls = self.run_script([DELL], [LAPTOP])
        self.assertEqual(calls, "")

    def test_a_leftover_deploy_file_is_ignored(self):
        state = self.tmp / ".aerospace-windows.json"
        state.write_text("[]")
        two_hours_ago = time.time() - 7200
        os.utime(state, (two_hours_ago, two_hours_ago))
        _, calls = self.run_script([DELL], [LAPTOP])
        self.assertIn("open", calls)

    def test_no_screens_does_nothing(self):
        _, calls = self.run_script([], [LAPTOP])
        self.assertEqual(calls, "")

    def test_not_running_stays_not_running(self):
        self.running.unlink()
        _, calls = self.run_script([DELL], [LAPTOP])
        self.assertEqual(calls, "")

    def test_a_wedged_server_is_reported(self):
        r, calls = self.run_script([DELL], [LAPTOP], code=1, AS_WEDGED="1")
        self.assertIn("did not quit", r.stderr)
        self.assertNotIn("open", calls)


if __name__ == "__main__":
    unittest.main()
