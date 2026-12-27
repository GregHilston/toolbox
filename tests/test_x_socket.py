"""bree's guards: Xvfb never picks the desktop's display, and a lost X socket comes back."""

from __future__ import annotations

import os
import socket
import subprocess
import tempfile
import unittest
from pathlib import Path

BREE = Path(__file__).resolve().parent.parent / "nixos/hosts/pcs/bree"


def run(script: str, *args: str, **env: str) -> str:
    # writeShellApplication runs the script under these flags.
    cmd = ["bash", "-euo", "pipefail", str(BREE / script), *args]
    return subprocess.run(cmd, env={**os.environ, **env}, capture_output=True, text=True, check=True).stdout


class Xvfb(unittest.TestCase):
    def args(self, *args: str) -> list[str]:
        return run("xvfb.sh", *args, XVFB="echo").split()

    def test_unnumbered_gets_a_high_display(self) -> None:
        number, *rest = self.args("-displayfd", "3", "-screen", "0", "640x480x24")
        self.assertRegex(number, r"^:\d+$")
        self.assertTrue(1000 <= int(number[1:]) < 51000)
        self.assertEqual(rest, ["-displayfd", "3", "-screen", "0", "640x480x24"])

    def test_a_given_display_is_kept(self) -> None:
        self.assertEqual(self.args("-ac", ":97"), ["-ac", ":97"])


class Heal(unittest.TestCase):
    def setUp(self) -> None:
        # macOS caps socket paths at 104 bytes.
        self.tmp = tempfile.TemporaryDirectory(dir="/tmp")
        self.x = Path(self.tmp.name) / "X7"
        self.spare = Path(self.tmp.name) / "X7_"

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def listen(self, path: Path) -> None:
        s = socket.socket(socket.AF_UNIX)
        self.addCleanup(s.close)
        s.bind(str(path))
        s.listen()

    def heal(self) -> str:
        return run("x-socket-heal.sh", SOCKET_DIR=self.tmp.name, DISPLAY=":7")

    def test_a_deleted_socket_comes_back(self) -> None:
        self.listen(self.spare)
        self.assertIn("restored", self.heal())
        self.assertTrue(self.x.samefile(self.spare))
        self.assertEqual(self.heal(), "")

    def test_a_stolen_socket_is_taken_back(self) -> None:
        self.listen(self.spare)
        self.listen(self.x)
        self.heal()
        self.assertTrue(self.x.samefile(self.spare))

    def test_no_spare_changes_nothing(self) -> None:
        self.listen(self.x)
        before = self.x.stat().st_ino
        self.assertEqual(self.heal(), "")
        self.assertEqual(self.x.stat().st_ino, before)


if __name__ == "__main__":
    unittest.main()
