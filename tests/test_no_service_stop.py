"""The no-service-stop hook spots commands that stop OrbStack, Docker or oMLX."""

from __future__ import annotations

import importlib.util
import unittest
from pathlib import Path

HOOK = Path(__file__).resolve().parent.parent / "dot" / "claude" / ".claude" / "hooks" / "no-service-stop.py"
spec = importlib.util.spec_from_file_location("_no_service_stop", HOOK)
hook = importlib.util.module_from_spec(spec)
spec.loader.exec_module(hook)

BLOCKED = [
    "orb stop",
    "orbctl stop",
    "orb restart",
    "/usr/local/bin/orbctl quit",
    "osascript -e 'quit app \"OrbStack\"'",
    "osascript -e 'tell application \"Docker\" to quit'",
    "killall OrbStack",
    "pkill -f omlx",
    "launchctl bootout gui/501/org.nixos.omlx",
    "launchctl kickstart -k gui/501/org.nixos.omlx",
    "launchctl bootout system/dev.orbstack.OrbStack",
    "brew services stop omlx",
    "brew services restart omlx",
    "ssh dungeon 'orb stop'",
    "ssh -o ConnectTimeout=5 dungeon 'launchctl kickstart -k gui/501/org.nixos.omlx'",
    "sleep 1 && orb stop",
    "bash -c 'orbctl stop'",
    "sudo killall OrbStack",
]

ALLOWED = [
    "orb status",
    "orb list",
    "orbctl start",
    "docker stop mycontainer",
    "docker ps",
    "docker logs omlx",
    "launchctl list | grep omlx",
    "launchctl print gui/501/org.nixos.omlx",
    "brew services list",
    "killall Finder",
    "tail -f ~/Library/Logs/omlx.log",
    "git commit -m 'document orb stop'",
    "echo orbctl stop",
    "orb stop # allow-service-stop",
    "ssh dungeon 'orb stop # allow-service-stop'",
    "ssh dungeon 'docker ps'",
]


class Refusal(unittest.TestCase):
    def test_blocked(self) -> None:
        for command in BLOCKED:
            with self.subTest(command=command):
                self.assertIsNotNone(hook.refusal(command))

    def test_allowed(self) -> None:
        for command in ALLOWED:
            with self.subTest(command=command):
                self.assertIsNone(hook.refusal(command))


if __name__ == "__main__":
    unittest.main()
