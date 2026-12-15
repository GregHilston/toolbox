"""claude-rc-watchdog.py restarts a server whose login died, then alerts once."""

from __future__ import annotations

import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock

os.environ.setdefault("CLAUDE_RC_LOGS", tempfile.mkdtemp())
from _loader import load  # noqa: E402

wd = load("claude-rc-watchdog.py")

# Lines dungeon logged, escape codes stripped (2026-12-14).
OLD_401 = b"[19:06:33] Session failed: RemoteIO: transport closed permanently (code 401) cse_011yc\n"
LOGGED_OUT = b"Error: You must be logged in to use Remote Control.\n"
READY_OLD = b"\xc2\xb7\xe2\x9c\x94\xef\xb8\x8e\xc2\xb7 Ready \xc2\xb7 notes \xc2\xb7 main\n"
CONNECTED_NEW = b"[2026-12-15T04:01:27.394Z] Connected \xc2\xb7 https://claude.ai/code/session_011\n"


class LoginDead(unittest.TestCase):
    def test_logged_out_is_dead(self):
        self.assertTrue(wd.login_dead(CONNECTED_NEW + LOGGED_OUT))

    def test_401_is_dead(self):
        self.assertTrue(wd.login_dead(READY_OLD + OLD_401))

    def test_one_failed_session_then_ready_is_alive(self):
        self.assertFalse(wd.login_dead(OLD_401 + READY_OLD))

    def test_healthy_new_format(self):
        self.assertFalse(wd.login_dead(CONNECTED_NEW))

    def test_empty_log_is_alive(self):
        self.assertFalse(wd.login_dead(b""))


class Check(unittest.TestCase):
    def setUp(self):
        tmp = Path(tempfile.mkdtemp())
        self.log = tmp / "toolbox.log"
        patches = [
            mock.patch.object(wd, "LOGS", tmp),
            mock.patch.object(wd, "STATE", tmp),
            mock.patch.object(wd, "run", return_value=""),
            mock.patch.object(wd, "alert"),
            mock.patch.object(wd.sys, "platform", "linux"),
        ]
        for p in patches:
            p.start()
            self.addCleanup(p.stop)

    def dead(self):
        self.log.write_bytes(LOGGED_OUT)
        wd.check("toolbox")

    def test_first_failure_restarts_without_alert(self):
        self.dead()
        wd.run.assert_called_once()
        self.assertEqual(self.log.read_bytes(), b"")
        wd.alert.assert_not_called()

    def test_still_dead_after_restart_alerts_once(self):
        self.dead()
        self.dead()
        self.dead()
        wd.alert.assert_called_once()

    def test_recovery_clears_the_mark(self):
        self.dead()
        self.log.write_bytes(CONNECTED_NEW)
        wd.check("toolbox")
        self.dead()
        wd.alert.assert_not_called()


if __name__ == "__main__":
    unittest.main()
