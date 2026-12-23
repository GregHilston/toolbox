"""Herdr stays out of what hosts install and what agents are told.

`hc` itself stays: the auto-factory and dradis call it, and it is installed by hand.
"""

from __future__ import annotations

import json
import re
import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
HERDR = re.compile(r"herdr", re.IGNORECASE)
# A private notes file whose name predates the move to T3.
ALLOWED = "herdr-rollout-plan"


def tracked(*patterns: str) -> list[Path]:
    out = subprocess.run(["git", "ls-files", "-z", "--", *patterns], cwd=ROOT,
                         capture_output=True, text=True, check=True).stdout
    return [ROOT / p for p in out.split("\0") if p]


def mentions(paths: list[Path]) -> list[str]:
    return [f"{p.relative_to(ROOT)}:{n}" for p in paths
            for n, line in enumerate(p.read_text().splitlines(), 1)
            if HERDR.search(line.replace(ALLOWED, ""))]


class NoHerdr(unittest.TestCase):
    def test_no_nix_installs_it(self) -> None:
        # Packages, casks, brews, stow modules and window rules all live in nix.
        self.assertEqual(mentions(tracked("*.nix")), [])

    def test_no_dotfile_package(self) -> None:
        self.assertEqual(tracked("dot/herdr*", "nixos/modules/programs/tui/herdr*"), [])

    def test_no_claude_hook_runs_it(self) -> None:
        settings = json.loads((ROOT / "claude/settings.json").read_text())
        commands = [h["command"] for groups in settings["hooks"].values()
                    for g in groups for h in g["hooks"]]
        self.assertEqual([c for c in commands if HERDR.search(c)], [])
        self.assertEqual(tracked("claude/hooks/*herdr*"), [])

    def test_no_skill_drives_it(self) -> None:
        self.assertEqual(tracked("claude/skills/*herdr*"), [])
        self.assertEqual(mentions(tracked("claude/skills/*/SKILL.md")), [])

    def test_no_shell_startup_mentions_it(self) -> None:
        self.assertEqual(mentions(tracked("dot/zsh/*", "nixos/modules/programs/tui/zsh/*")), [])

    def test_no_instruction_points_to_it(self) -> None:
        docs = tracked("CLAUDE.md", "*/CLAUDE.md", "claude/docs/*.md")
        self.assertEqual(mentions(docs), [])


if __name__ == "__main__":
    unittest.main()
