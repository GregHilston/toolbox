"""aerospace-restore-state.sh with AeroSpace stubbed, so no real window moves.

Homebrew upgrades AeroSpace under the running process, which then misses new apps.
The script must restart it exactly then, and leave windows alone otherwise.
"""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "bin" / "aerospace-restore-state.sh"
OLD, NEW = "0.22.2-Beta aaa", "0.23.0-Beta bbb"

# $AS_SERVER holds the running version; no file means not running.
STUBS = {
    "aerospace": """
case "$1" in
  --version)
    echo "aerospace CLI client version: $AS_INSTALLED"
    [ ! -f "$AS_SERVER" ] || echo "AeroSpace.app server version: $(cat "$AS_SERVER")" ;;
  list-windows) [ -f "$AS_SERVER" ] && cat "$AS_WINDOWS" ;;
  *) echo "aerospace $*" >> "$AS_CALLS" ;;
esac""",
    "pgrep": '[ -f "$AS_SERVER" ]',
    "pkill": 'echo "pkill $*" >> "$AS_CALLS"; [ -n "${AS_WEDGED:-}" ] || rm -f "$AS_SERVER"',
    "open": 'echo "open $*" >> "$AS_CALLS"; echo "$AS_INSTALLED" > "$AS_SERVER"',
    "osascript": 'echo osascript >> "$AS_CALLS"',
}


def window(wid: int, workspace: str) -> dict:
    return {"window-id": wid, "workspace": workspace, "app-name": f"App{wid}", "window-title": "t"}


@unittest.skipUnless(shutil.which("jq"), "needs jq")
class TestAerospaceRestoreState(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.tmp)
        stubs = self.tmp / "stubs"
        stubs.mkdir()
        for name, body in STUBS.items():
            (stubs / name).write_text(f"#!/bin/sh\n{body}\n")
            (stubs / name).chmod(0o755)
        self.server = self.tmp / "server"
        self.calls = self.tmp / "calls"
        self.calls.touch()
        self.state = self.tmp / ".aerospace-windows.json"
        self.state.write_text(json.dumps([window(1, "3"), window(2, "8")]))
        (self.tmp / ".aerospace-minimized.json").write_text("[]")
        (self.tmp / ".aerospace-windows-focused.txt").write_text("8\n")
        (self.tmp / "windows").write_text(json.dumps([window(1, "1"), window(2, "8")]))
        self.env = {
            **os.environ,
            "PATH": f"{stubs}:{os.environ['PATH']}",
            "HOME": str(self.tmp),
            "AS_INSTALLED": NEW,
            "AS_SERVER": str(self.server),
            "AS_WINDOWS": str(self.tmp / "windows"),
            "AS_CALLS": str(self.calls),
            "QUIT_POLL": "0",
            "SETTLE": "0",
        }

    def run_script(self, **extra) -> tuple[subprocess.CompletedProcess, str]:
        r = subprocess.run(["bash", str(SCRIPT)], env={**self.env, **extra},
                           capture_output=True, text=True, timeout=60)
        self.assertEqual(r.returncode, 0, r.stderr)
        return r, self.calls.read_text()

    def leftovers(self) -> list[str]:
        return [p.name for p in self.tmp.glob(".aerospace-*")]

    def test_an_upgrade_restarts_and_restores(self):
        self.server.write_text(OLD)
        r, calls = self.run_script()
        self.assertIn("0.22.2-Beta -> 0.23.0-Beta", r.stdout)
        self.assertLess(calls.index("pkill -x AeroSpace"), calls.index("open -g -a AeroSpace"))
        self.assertIn("move-node-to-workspace --window-id 1 3", calls)
        self.assertNotIn("--window-id 2", calls)
        self.assertIn("aerospace workspace 8", calls)
        self.assertEqual(self.leftovers(), [])

    def test_no_upgrade_only_reloads_config(self):
        self.server.write_text(NEW)
        _, calls = self.run_script()
        self.assertEqual(calls, "aerospace reload-config\n")
        self.assertEqual(self.leftovers(), [])

    def test_an_upgrade_without_saved_state_still_restarts(self):
        self.state.unlink()
        self.server.write_text(OLD)
        _, calls = self.run_script()
        self.assertIn("open -g -a AeroSpace", calls)
        self.assertNotIn("move-node", calls)

    def test_not_running_stays_not_running(self):
        _, calls = self.run_script()
        self.assertEqual(calls, "")

    def test_a_wedged_server_is_reported(self):
        self.server.write_text(OLD)
        r, calls = self.run_script(AS_WEDGED="1")
        self.assertIn("did not quit", r.stderr)
        self.assertNotIn("open", calls)


if __name__ == "__main__":
    unittest.main()
