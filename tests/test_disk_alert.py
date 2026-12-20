"""disk-alert sends one Pushover per crossing of 90% and one all clear."""

from __future__ import annotations

import os
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "nixos/modules/common/disk-alert.sh"
DF = '#!/bin/sh\nprintf "Use%%\\n %s\\n" "$(cat "$USED")"\n'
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

    def run_at(self, used: int | str, **env: str) -> subprocess.CompletedProcess:
        (self.d / "used").write_text(used if isinstance(used, str) else f"{used}%")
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
        self.assertTrue(args.startswith("ARGS -q "))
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

    def test_missing_env_file_says_run_just_secrets(self) -> None:
        (self.d / ".env").unlink()
        out = self.run_at(95)
        self.assertNotEqual(out.returncode, 0)
        self.assertIn("just secrets", out.stderr)
        self.assertEqual(self.sends(), [])

    def test_non_numeric_df_changes_nothing(self) -> None:
        self.run_at(95)
        out = self.run_at("-")
        self.assertNotEqual(out.returncode, 0)
        self.assertIn("no percentage", out.stderr)
        self.assertEqual(len(self.sends()), 1)
        self.assertEqual((self.d / "state/alerted").read_text(), "1")

    def test_state_is_rewritten_in_place(self) -> None:
        self.run_at(50)
        state = self.d / "state/alerted"
        inode = state.stat().st_ino
        self.run_at(95)
        self.run_at(50)
        self.assertEqual(state.stat().st_ino, inode)
        self.assertEqual(state.read_text(), "0")

    def test_failed_send_retries_next_run(self) -> None:
        self.assertNotEqual(self.run_at(95, CURL_EXIT="7").returncode, 0)
        self.assertEqual(self.run_at(95).returncode, 0)
        self.assertEqual(len(self.sends()), 2)


if __name__ == "__main__":
    unittest.main()
