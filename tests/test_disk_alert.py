"""disk-alert sends one Pushover per crossing of 90% and one all clear."""

from __future__ import annotations

import os
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "nixos/modules/common/disk-alert.sh"
DF = '#!/bin/sh\nprintf "Use%%\\n %s%%\\n" "$(cat "$USED")"\n'
# Logs its argv and the config it read from stdin.
CURL = '#!/bin/sh\n{ echo "ARGS $*"; cat; } >> "$LOG"\nexit "${CURL_EXIT:-0}"\n'


class DiskAlert(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        d = self.d = Path(self.tmp.name)
        for name, body in (("df", DF), ("curl", CURL)):
            (d / name).write_text(body)
            (d / name).chmod(0o755)
        (d / "state").mkdir()
        (d / ".env").write_text("OMLX_API_KEY=x\nPUSHOVER_USER_KEY=uk\nPUSHOVER_WORK_API_KEY=tk\n")

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def run_at(self, used: int, **env: str) -> subprocess.CompletedProcess:
        (self.d / "used").write_text(str(used))
        env = {
            **os.environ,
            "DF": str(self.d / "df"),
            "CURL": str(self.d / "curl"),
            "USED": str(self.d / "used"),
            "LOG": str(self.d / "log"),
            "HOST": "testhost",
            "SECRETS_FILE": str(self.d / ".env"),
            "STATE_DIRECTORY": str(self.d / "state"),
            **env,
        }
        # writeShellApplication runs the script under these flags.
        return subprocess.run(["bash", "-euo", "pipefail", str(SCRIPT)], env=env, capture_output=True, text=True)

    def sends(self) -> list[str]:
        log = self.d / "log"
        return [line for line in log.read_text().splitlines() if "message=" in line] if log.exists() else []

    def test_once_per_crossing_then_all_clear(self) -> None:
        for used in (50, 90, 95, 97, 89, 80, 91):
            self.assertEqual(self.run_at(used).returncode, 0)
        sends = self.sends()
        self.assertEqual(len(sends), 3)
        self.assertIn("testhost: / is 90% full", sends[0])
        self.assertIn("back to 89%", sends[1])
        self.assertIn("is 91% full", sends[2])

    def test_keys_go_on_stdin_not_argv(self) -> None:
        self.run_at(95)
        log = (self.d / "log").read_text()
        args = next(line for line in log.splitlines() if line.startswith("ARGS"))
        self.assertNotIn("uk", args.split())
        self.assertNotIn("tk", args)
        self.assertIn('form-string = "user=uk"', log)
        self.assertIn('form-string = "token=tk"', log)

    def test_missing_keys_fails_and_retries(self) -> None:
        (self.d / ".env").write_text("OMLX_API_KEY=x\n")
        out = self.run_at(95)
        self.assertNotEqual(out.returncode, 0)
        self.assertIn("just secrets", out.stderr)
        self.assertEqual(self.sends(), [])
        (self.d / ".env").write_text("PUSHOVER_USER_KEY=uk\nPUSHOVER_WORK_API_KEY=tk\n")
        self.assertEqual(self.run_at(95).returncode, 0)
        self.assertEqual(len(self.sends()), 1)

    def test_failed_send_retries_next_run(self) -> None:
        self.assertNotEqual(self.run_at(95, CURL_EXIT="7").returncode, 0)
        self.assertEqual(self.run_at(95).returncode, 0)
        self.assertEqual(len(self.sends()), 2)


if __name__ == "__main__":
    unittest.main()
