"""A new worktree gets the main checkout's .pre-commit-config.yaml."""

from __future__ import annotations

import subprocess
import tempfile
import unittest
from pathlib import Path

HOOK = Path(__file__).resolve().parent.parent / "bin" / "post-checkout-precommit-link"


def git(cwd: Path, *args: str) -> None:
    subprocess.run(["git", "-C", str(cwd), *args], check=True, capture_output=True)


class WorktreeLink(unittest.TestCase):
    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.main = Path(tmp.name).resolve() / "main"
        self.wt = Path(tmp.name).resolve() / "wt"
        self.main.mkdir()
        git(self.main, "init", "-q")
        git(self.main, "-c", "user.name=t", "-c", "user.email=t@t", "commit", "-q", "--allow-empty", "-m", "x")
        hook = self.main / ".git" / "hooks" / "post-checkout"
        hook.write_bytes(HOOK.read_bytes())
        hook.chmod(0o755)

    def test_links_config_into_new_worktree(self) -> None:
        (self.main / ".pre-commit-config.yaml").write_text("repos: []\n")
        git(self.main, "worktree", "add", "-q", str(self.wt), "-b", "b")
        link = self.wt / ".pre-commit-config.yaml"
        self.assertEqual(link.read_text(), "repos: []\n")

    def test_no_main_config_is_not_an_error(self) -> None:
        git(self.main, "worktree", "add", "-q", str(self.wt), "-b", "b")
        self.assertFalse((self.wt / ".pre-commit-config.yaml").exists())


if __name__ == "__main__":
    unittest.main()
