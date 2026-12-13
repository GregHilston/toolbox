"""bin/wt-done.sh removes a merged, clean linked worktree and nothing else."""

from __future__ import annotations

import os
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "bin" / "wt-done.sh"
GIT_ENV = {
    "GIT_AUTHOR_NAME": "t", "GIT_AUTHOR_EMAIL": "t@t", "GIT_COMMITTER_NAME": "t",
    "GIT_COMMITTER_EMAIL": "t@t", "GIT_CONFIG_GLOBAL": "/dev/null",
}  # fmt: skip


def git(cwd, *args):
    env = {**os.environ, **GIT_ENV}
    return subprocess.run(["git", "-C", str(cwd), *args], check=True, capture_output=True, text=True, env=env).stdout


class TestWtDone(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        root = Path(self._tmp.name).resolve()
        self.root = root
        bin_dir = root / "bin"
        bin_dir.mkdir()
        # Stub gh: prints $GH_HEADS, one merged-PR head per line.
        stub = bin_dir / "gh"
        stub.write_text('#!/bin/sh\nprintf "%s" "${GH_HEADS:-}"\n')
        stub.chmod(0o755)
        self.env = {**os.environ, **GIT_ENV, "PATH": f"{bin_dir}:{os.environ['PATH']}"}
        origin = root / "origin.git"
        git(root, "init", "-q", "--bare", "-b", "main", str(origin))
        self.main = root / "main"
        git(root, "clone", "-q", str(origin), str(self.main))
        (self.main / "f").write_text("a\n")
        git(self.main, "add", "f")
        git(self.main, "commit", "-qm", "init")
        git(self.main, "push", "-q", "origin", "main")

    def worktree(self, name, commit=False):
        path = self.root / name
        git(self.main, "worktree", "add", "-q", "-b", name, str(path))
        if commit:
            (path / name).write_text("x\n")
            git(path, "add", name)
            git(path, "commit", "-qm", name)
        return path

    def run_script(self, *args, heads=""):
        env = {**self.env, "GH_HEADS": heads}
        return subprocess.run([str(SCRIPT), *map(str, args)], capture_output=True, text=True, env=env, cwd=self.root)

    def branches(self):
        return git(self.main, "branch", "--format=%(refname:short)").split()

    def test_ancestor_branch_is_removed_with_its_branch(self):
        wt = self.worktree("done")
        result = self.run_script(wt)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(wt.exists())
        self.assertNotIn("done", self.branches())

    def test_locked_worktree_is_removed(self):
        wt = self.worktree("locked")
        git(self.main, "worktree", "lock", str(wt))
        self.assertEqual(self.run_script(wt).returncode, 0)
        self.assertFalse(wt.exists())

    def test_squash_merged_pr_counts(self):
        wt = self.worktree("squashed", commit=True)
        tip = git(wt, "rev-parse", "HEAD").strip()
        result = self.run_script(wt, heads=tip + "\n")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(wt.exists())
        self.assertNotIn("squashed", self.branches())

    def test_commit_after_merged_pr_head_is_refused(self):
        wt = self.worktree("late", commit=True)
        old = git(wt, "rev-parse", "HEAD").strip()
        (wt / "more").write_text("y\n")
        git(wt, "add", "more")
        git(wt, "commit", "-qm", "more")
        self.assertNotEqual(self.run_script(wt, heads=old + "\n").returncode, 0)
        self.assertTrue(wt.exists())

    def test_unmerged_is_refused(self):
        wt = self.worktree("wip", commit=True)
        self.assertNotEqual(self.run_script(wt).returncode, 0)
        self.assertTrue(wt.exists())
        self.assertIn("wip", self.branches())

    def test_dirty_is_refused(self):
        for name, dirty in (("untracked", "new"), ("modified", "f")):
            with self.subTest(name):
                wt = self.worktree(name)
                (wt / dirty).write_text("changed\n")
                self.assertNotEqual(self.run_script(wt).returncode, 0)
                self.assertTrue(wt.exists())

    def test_main_checkout_is_refused(self):
        self.assertNotEqual(self.run_script(self.main).returncode, 0)
        self.assertTrue((self.main / ".git").is_dir())

    def test_other_directories_are_refused(self):
        plain = self.root / "plain"
        plain.mkdir()
        (plain / "keep").write_text("x")
        sub = self.main / "sub"
        sub.mkdir()
        for target in (plain, sub, self.root / "missing", self.root / "origin.git"):
            with self.subTest(target=target.name):
                self.assertNotEqual(self.run_script(target).returncode, 0)
        self.assertTrue((plain / "keep").exists())
        self.assertTrue(sub.exists())

    def test_symlink_to_main_checkout_is_refused(self):
        link = self.root / "link"
        link.symlink_to(self.main)
        self.assertNotEqual(self.run_script(link).returncode, 0)
        self.assertTrue((self.main / "f").exists())

    def test_forged_git_file_is_refused(self):
        fake = self.root / "fake"
        fake.mkdir()
        (fake / ".git").write_text(f"gitdir: {self.main}/.git\n")
        (fake / "keep").write_text("x")
        self.assertNotEqual(self.run_script(fake).returncode, 0)
        self.assertTrue((fake / "keep").exists())


if __name__ == "__main__":
    unittest.main()
