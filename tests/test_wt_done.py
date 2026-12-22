"""bin/wt-done.sh removes a merged, clean linked worktree and nothing else."""

from __future__ import annotations

import os
import re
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
        # Stub gh: compare status, commit PR heads, else merged-PR heads one per line.
        stub = bin_dir / "gh"
        stub.write_text(
            '#!/bin/sh\n[ "$1" = api ] && { case "$2" in */commits/*) printf "%s" "${STUB_PULLS:-}";; */pulls/7) echo "${STUB_PR7:-false}";; *) echo "${STUB_STATUS:-ahead}";; esac; exit 0; }\nprintf "%s" "${STUB_HEADS:-}"\n'
        )
        stub.chmod(0o755)
        self.env = {**os.environ, **GIT_ENV, "PATH": f"{bin_dir}:{os.environ['PATH']}"}
        origin = root / "origin.git"
        git(root, "init", "-q", "--bare", "-b", "main", str(origin))
        self.main = root / "main"
        git(root, "clone", "-q", str(origin), str(self.main))
        (self.main / "f").write_text("a\n")
        node = "node_modules/\nworkbench/dist/\ntest-results/\nscreenshots/\n.e2e/\n"
        checks = ".mypy_cache/\n.import_linter_cache/\n.coverage\n"
        (self.main / ".gitignore").write_text(node + checks + ".env\n.venv/\nresult\nsub/\n.pre-commit-config.yaml\n*.x86_64\n__pycache__/\n.pytest_cache/\n.ruff_cache/\n.verify/\n.godot/\n")
        git(self.main, "add", "f", ".gitignore")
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

    def patched(self, trusted_path=True):
        """A copy that accepts the local origin, and optionally the stub gh."""
        text = SCRIPT.read_text()
        text = re.sub(r"^ORIGIN_RE=.*$", "ORIGIN_RE='.'", text, flags=re.M)
        if trusted_path:
            text = re.sub(r"^TRUSTED_PATH=.*$", f'TRUSTED_PATH="{self.env["PATH"]}"', text, flags=re.M)
        copy = self.root / ("patched-tp.sh" if trusted_path else "patched.sh")
        copy.write_text(text)
        copy.chmod(0o755)
        return copy

    def run_script(self, *args, heads="", status="behind", script=None, env=None, pulls=""):
        env = {**self.env, "STUB_PULLS": pulls, "STUB_HEADS": heads, "STUB_STATUS": status, **(env or {})}
        script = script or self.patched()
        return subprocess.run([str(script), *map(str, args)], capture_output=True, text=True, env=env, cwd=self.root)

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
        result = self.run_script(wt, heads=tip + "\n", status="ahead")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(wt.exists())
        self.assertNotIn("squashed", self.branches())

    def test_commit_after_merged_pr_head_is_refused(self):
        wt = self.worktree("late", commit=True)
        old = git(wt, "rev-parse", "HEAD").strip()
        (wt / "more").write_text("y\n")
        git(wt, "add", "more")
        git(wt, "commit", "-qm", "more")
        self.assertNotEqual(self.run_script(wt, heads=old + "\n", status="ahead").returncode, 0)
        self.assertTrue(wt.exists())

    def test_unmerged_is_refused(self):
        wt = self.worktree("wip", commit=True)
        self.assertNotEqual(self.run_script(wt, status="ahead").returncode, 0)
        self.assertTrue(wt.exists())
        self.assertIn("wip", self.branches())

    def test_dirty_is_refused(self):
        for name, dirty in (("untracked", "new"), ("modified", "f")):
            with self.subTest(name):
                wt = self.worktree(name)
                (wt / dirty).write_text("changed\n")
                self.assertNotEqual(self.run_script(wt).returncode, 0)
                self.assertTrue(wt.exists())

    def test_ignored_files_are_refused_but_rebuildable_dirs_pass(self):
        wt = self.worktree("secret")
        (wt / ".env").write_text("KEY=1\n")
        result = self.run_script(wt)
        self.assertNotEqual(result.returncode, 0)
        self.assertTrue((wt / ".env").exists())
        (wt / ".env").unlink()
        (wt / ".venv").mkdir()
        (wt / ".venv" / "pyvenv.cfg").write_text("x")
        (wt / ".venv" / "x").write_text("x")
        result = self.run_script(wt)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(wt.exists())

    def test_config_cannot_hide_untracked_files(self):
        wt = self.worktree("hidden")
        git(self.main, "config", "status.showUntrackedFiles", "no")
        (wt / "new").write_text("x")
        self.assertNotEqual(self.run_script(wt).returncode, 0)
        env = {"GIT_CONFIG_COUNT": "1", "GIT_CONFIG_KEY_0": "status.showUntrackedFiles", "GIT_CONFIG_VALUE_0": "no"}
        self.assertNotEqual(self.run_script(wt, env=env).returncode, 0)
        self.assertTrue((wt / "new").exists())

    def test_fake_gh_on_path_is_ignored(self):
        wt = self.worktree("faked", commit=True)
        tip = git(wt, "rev-parse", "HEAD").strip()
        fake = self.root / "fake"
        fake.mkdir()
        marker = self.root / "fake-ran"
        (fake / "gh").write_text(f'#!/bin/sh\ntouch {marker}\necho {tip}\n')
        (fake / "gh").chmod(0o755)
        script = self.patched(trusted_path=False)
        env = {"PATH": f"{fake}:{os.environ['PATH']}", "GH_REPO": "x/y"}
        self.assertNotEqual(self.run_script(wt, script=script, env=env).returncode, 0)
        self.assertFalse(marker.exists())
        self.assertTrue(wt.exists())

    def test_local_repo_cannot_vouch_for_unmerged_commits(self):
        wt = self.worktree("forged", commit=True)
        git(wt, "push", "-q", "origin", "forged:main")
        git(self.main, "config", f"url.{self.root}/origin.git.insteadOf", "https://github.com/GregHilston/x")
        result = self.run_script(wt, status="ahead")
        self.assertNotEqual(result.returncode, 0)
        self.assertTrue(wt.exists())

    def test_hidden_tracked_edits_are_refused(self):
        for flag in ("--skip-worktree", "--assume-unchanged"):
            with self.subTest(flag):
                wt = self.worktree("hide" + flag[2:6])
                git(wt, "update-index", flag, "f")
                (wt / "f").write_text("precious\n")
                self.assertNotEqual(self.run_script(wt).returncode, 0)
                self.assertTrue(wt.exists())

    def test_allowlist_is_narrow(self):
        plain = self.worktree("plain")
        (plain / ".venv").mkdir()
        (plain / ".venv" / "notes").write_text("precious")
        self.assertNotEqual(self.run_script(plain).returncode, 0)
        secret = self.worktree("secret-result")
        (secret / "result").write_text("KEY")
        self.assertNotEqual(self.run_script(secret).returncode, 0)
        nested = self.worktree("nested")
        (nested / "sub" / ".venv").mkdir(parents=True)
        (nested / "sub" / ".venv" / "pyvenv.cfg").write_text("x")
        self.assertNotEqual(self.run_script(nested).returncode, 0)
        for wt in (plain, secret, nested):
            self.assertTrue(wt.exists())

    def test_rebuildable_ignored_entries_pass(self):
        wt = self.worktree("caches")
        (wt / "result").symlink_to("/etc")
        (wt / ".pre-commit-config.yaml").symlink_to("/nonexistent")
        deep = wt / "a" / "b" / "__pycache__"
        deep.mkdir(parents=True)
        (deep / "m.cpython-312.pyc").write_text("x")
        for cache in (".pytest_cache", "a/.ruff_cache"):
            (wt / cache / "v").mkdir(parents=True)
            (wt / cache / "CACHEDIR.TAG").write_text("x")
            (wt / cache / "v" / "lastfailed").write_text("{}")
        result = self.run_script(wt)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(wt.exists())

    def test_godot_cache_beside_tracked_project_passes(self):
        for name, prefix in (("godot-root", ""), ("godot-nested", "game/")):
            with self.subTest(name):
                wt = self.worktree(name)
                (wt / prefix).mkdir(parents=True, exist_ok=True)
                (wt / prefix / "project.godot").write_text("x")
                git(wt, "add", f"{prefix}project.godot")
                git(wt, "commit", "-qm", "godot")
                (wt / prefix / ".godot" / "imported").mkdir(parents=True)
                (wt / prefix / ".godot" / "imported" / "a.ctex").write_text("x")
                (wt / ".verify" / "1").mkdir(parents=True)
                (wt / ".verify" / "CACHEDIR.TAG").write_text("x")
                (wt / ".verify" / "1" / "index.html").write_text("x")
                tip = git(wt, "rev-parse", "HEAD").strip()
                result = self.run_script(wt, heads=tip, status="ahead")
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertFalse(wt.exists())

    def test_godot_cache_without_tracked_project_is_refused(self):
        cases = {"no-project": None, "untracked-project": "project.godot", "project-elsewhere": "other/project.godot"}
        for name, project in cases.items():
            with self.subTest(name):
                wt = self.worktree(name)
                if project:
                    (wt / project).parent.mkdir(parents=True, exist_ok=True)
                    (wt / project).write_text("x")
                    if "/" in project:
                        git(wt, "add", project)
                        git(wt, "commit", "-qm", "p")
                (wt / ".godot").mkdir()
                (wt / ".godot" / "notes").write_text("precious")
                tip = git(wt, "rev-parse", "HEAD").strip()
                self.assertNotEqual(self.run_script(wt, heads=tip, status="ahead").returncode, 0)
                self.assertTrue((wt / ".godot" / "notes").exists())

    def test_look_alike_ignored_entries_are_refused(self):
        cases = {
            "pycache-txt": ("__pycache__/notes.txt", None),
            "real-config": (".pre-commit-config.yaml", None),
            "untagged-cache": (".pytest_cache/v/x", None),
            "tag-elsewhere": ("a/.ruff_cache/x", "CACHEDIR.TAG"),
            "untagged-verify": (".verify/1/index.html", None),
        }
        for name, (path, tag) in cases.items():
            with self.subTest(name):
                wt = self.worktree(name)
                file = wt / path
                file.parent.mkdir(parents=True, exist_ok=True)
                file.write_text("precious")
                if tag:
                    (wt / tag).write_text("x")
                self.assertNotEqual(self.run_script(wt).returncode, 0)
                self.assertTrue(file.exists())

    def test_ignored_root_dist_passes(self):
        wt = self.worktree("dist-ok")
        (wt / "dist").mkdir()
        (wt / "dist" / "Game.x86_64").write_text("x")
        result = self.run_script(wt)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(wt.exists())

    def test_dist_look_alikes_are_refused(self):
        wt = self.worktree("dist-untracked")
        (wt / "dist").mkdir()
        (wt / "dist" / "Game.x86_64").write_text("x")
        (wt / "dist" / "notes.txt").write_text("precious")
        nested = self.worktree("dist-nested")
        (nested / "foo" / "dist").mkdir(parents=True)
        (nested / "foo" / "dist" / "Game.x86_64").write_text("x")
        linked = self.worktree("dist-link")
        (linked / "dist").symlink_to(self.main)
        for each in (wt, nested, linked):
            with self.subTest(each.name):
                self.assertNotEqual(self.run_script(each).returncode, 0)
                self.assertTrue(each.exists())

    def test_detached_tip_of_merged_pr_is_removed(self):
        wt = self.worktree("review", commit=True)
        git(wt, "checkout", "-q", "--detach")
        tip = git(wt, "rev-parse", "HEAD").strip()
        result = self.run_script(wt, status="ahead", pulls=tip + "\n")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(wt.exists())

    def test_detached_tip_without_merged_pr_is_refused(self):
        wt = self.worktree("review-open", commit=True)
        git(wt, "checkout", "-q", "--detach")
        other = git(self.main, "rev-parse", "HEAD").strip()
        for pulls in ("", other + "\n"):
            with self.subTest(pulls=pulls):
                self.assertNotEqual(self.run_script(wt, status="ahead", pulls=pulls).returncode, 0)
                self.assertTrue(wt.exists())

    def test_node_and_workbench_output_passes_beside_a_tracked_package(self):
        wt = self.worktree("node")
        (wt / "workbench").mkdir()
        (wt / "workbench" / "package.json").write_text("{}")
        git(wt, "add", "workbench/package.json")
        git(wt, "commit", "-qm", "node")
        for path in ("node_modules/a/node_modules/b/i.js", "dist/i.js", "test-results/r", "screenshots/a b.png", ".e2e/main/w.db"):
            file = wt / "workbench" / path
            file.parent.mkdir(parents=True)
            file.write_text("x")
        tip = git(wt, "rev-parse", "HEAD").strip()
        result = self.run_script(wt, heads=tip, status="ahead")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(wt.exists())

    def test_node_and_workbench_look_alikes_are_refused(self):
        cases = {
            "no-package": "node_modules/x",
            "no-workbench": "workbench/screenshots/a b.png",
            "root-shots": "screenshots/x",
        }
        for name, path in cases.items():
            with self.subTest(name):
                wt = self.worktree(name)
                file = wt / path
                file.parent.mkdir(parents=True)
                file.write_text("precious")
                self.assertNotEqual(self.run_script(wt).returncode, 0)
                self.assertTrue(file.exists())

    def test_type_check_caches_coverage_and_review_context_pass(self):
        wt = self.worktree("checks")
        for cache in (".mypy_cache", ".import_linter_cache"):
            (wt / cache).mkdir()
            (wt / cache / "CACHEDIR.TAG").write_text("x")
            (wt / cache / "data").write_text("x")
        (wt / ".coverage").write_text("x")
        (wt / ".verify").mkdir()
        (wt / ".verify" / "context.md").write_text("x")
        result = self.run_script(wt)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(wt.exists())

    def test_rebased_review_checkout_of_a_merged_pr_is_removed(self):
        for name in ("x-review-7", "x-review-v04-7"):
            with self.subTest(name):
                wt = self.worktree(name, commit=True)
                git(wt, "checkout", "-q", "--detach")
                result = self.run_script(wt, status="diverged", env={"STUB_PR7": "true"})
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertFalse(wt.exists())

    def test_review_checkout_without_merged_pr_or_pushed_commit_is_refused(self):
        cases = {
            "open-review-7": ("diverged", "false", True),
            "local-review-7": ('{"message":"Not Found"}', "true", True),
            "branch-review-7": ("diverged", "true", False),
            "x-review-slot-7": ("diverged", "true", True),
        }
        for name, (status, merged, detach) in cases.items():
            with self.subTest(name):
                wt = self.worktree(name, commit=True)
                if detach:
                    git(wt, "checkout", "-q", "--detach")
                self.assertNotEqual(self.run_script(wt, status=status, env={"STUB_PR7": merged}).returncode, 0)
                self.assertTrue(wt.exists())

    def test_paused_rebase_is_refused(self):
        wt = self.worktree("rebasing")
        gitdir = Path(git(wt, "rev-parse", "--absolute-git-dir").strip())
        for state in ("rebase-merge", "rebase-apply"):
            with self.subTest(state):
                (gitdir / state).mkdir()
                self.assertNotEqual(self.run_script(wt).returncode, 0)
                self.assertTrue(wt.exists())
                (gitdir / state).rmdir()

    def test_failed_status_is_refused(self):
        wt = self.worktree("status-fails")
        (wt / ".env").write_text("KEY=1\n")
        real = subprocess.run(["which", "git"], capture_output=True, text=True, check=True).stdout.strip()
        fake = self.root / "bin" / "git"
        fake.write_text(f'#!/bin/sh\nfor a; do [ "$a" = status ] && exit 128; done\nexec {real} "$@"\n')
        fake.chmod(0o755)
        result = self.run_script(wt)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("git status failed", result.stderr)
        self.assertTrue((wt / ".env").exists())

    def test_branch_that_moved_during_the_checks_is_kept(self):
        wt = self.worktree("moved")
        later = git(wt, "commit-tree", "HEAD^{tree}", "-p", "HEAD", "-m", "later").strip()
        stub = self.root / "bin" / "gh"
        stub.write_text(f"#!/bin/sh\ngit -C {wt} update-ref refs/heads/moved {later}\necho behind\n")
        self.assertNotEqual(self.run_script(wt).returncode, 0)
        self.assertEqual(git(self.main, "rev-parse", "moved").strip(), later)

    def test_non_github_origin_is_refused(self):
        wt = self.worktree("elsewhere")
        result = self.run_script(wt, script=SCRIPT)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("origin", result.stderr)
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
        # A hand-written admin entry that points back is still not a real worktree.
        admin = self.main / ".git" / "worktrees" / "fake"
        admin.mkdir(parents=True)
        (admin / "gitdir").write_text(f"{fake}/.git\n")
        (admin / "HEAD").write_text(git(self.main, "rev-parse", "HEAD"))
        (admin / "commondir").write_text("../..\n")
        (fake / ".git").write_text(f"gitdir: {admin}\n")
        self.assertNotEqual(self.run_script(fake).returncode, 0)
        self.assertTrue((fake / "keep").exists())


if __name__ == "__main__":
    unittest.main()
