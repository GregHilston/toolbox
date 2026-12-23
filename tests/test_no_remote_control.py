"""Remote Control stays off: no setting turns it on and no host serves it."""

from __future__ import annotations

import json
import re
import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SERVES = re.compile(r"claude-rc|claude remote-control|claude_rc", re.IGNORECASE)


def tracked(*patterns: str) -> list[Path]:
    out = subprocess.run(["git", "ls-files", "-z", "--", *patterns], cwd=ROOT,
                         capture_output=True, text=True, check=True).stdout
    return [ROOT / p for p in out.split("\0") if p]


class NoRemoteControl(unittest.TestCase):
    def test_settings_forbid_it(self) -> None:
        settings = json.loads((ROOT / "claude/settings.json").read_text())
        self.assertIs(settings.get("disableRemoteControl"), True)
        # Dead weight once Remote Control is disabled.
        self.assertNotIn("remoteControlAtStartup", settings)

    def test_no_server_script_or_layout(self) -> None:
        self.assertEqual(tracked("bin/claude-rc*", "dot/zellij/*/*/layouts/claude-rc*"), [])

    def test_no_host_serves_it(self) -> None:
        hits = [str(p.relative_to(ROOT)) for p in tracked("*.nix") if SERVES.search(p.read_text())]
        self.assertEqual(hits, [])

    def test_no_shell_alias_starts_it(self) -> None:
        zshrc = (ROOT / "dot/zsh/.zshrc").read_text()
        self.assertIsNone(re.search(r"^rc\(\)", zshrc, re.MULTILINE))
        self.assertNotIn("zellij --layout claude-rc", zshrc)


if __name__ == "__main__":
    unittest.main()
