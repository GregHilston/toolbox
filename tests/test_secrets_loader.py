"""Secrets are read at call time, never exported into shells."""

from __future__ import annotations

import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

REPO = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(REPO / "bin"))
from toolbox_secrets import secret  # noqa: E402

WITH_SECRETS = REPO / "bin" / "with-secrets"


class TestSecrets(unittest.TestCase):
    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        d = Path(tmp.name) / "nixos" / "secrets"
        d.mkdir(parents=True)
        (d / ".env").write_text("A_KEY=aaa\nexport B_KEY='bbb'\nC_KEY=ccc\n")
        self.home = tmp.name

    def test_secret_reads_the_file_and_env_wins(self):
        with mock.patch.dict(os.environ, {"TOOLBOX_HOME": self.home, "B_KEY": "env"}):
            self.assertEqual(secret("A_KEY"), "aaa")
            self.assertEqual(secret("B_KEY"), "env")
            self.assertEqual(secret("NOPE"), "")

    def run_with(self, *args: str) -> str:
        env = {"PATH": os.environ["PATH"], "TOOLBOX_HOME": self.home}
        return subprocess.run([str(WITH_SECRETS), *args], env=env, capture_output=True, text=True, check=True).stdout

    def test_with_secrets_exports_the_whole_file_by_default(self):
        self.assertEqual(self.run_with("sh", "-c", 'echo "$A_KEY $B_KEY $C_KEY"').strip(), "aaa bbb ccc")

    def test_with_secrets_limits_to_named_keys(self):
        self.assertEqual(self.run_with("B_KEY", "--", "sh", "-c", 'echo "[$A_KEY][$B_KEY][$C_KEY]"').strip(), "[][bbb][]")


if __name__ == "__main__":
    unittest.main()
