"""The merge hook blocks a bree-touching PR only when its head lacks a green build."""

from __future__ import annotations

import importlib.util
import io
import json
import os
import subprocess
import unittest
from contextlib import redirect_stderr
from pathlib import Path
from unittest import mock

HOOK = Path(__file__).resolve().parent.parent / "claude" / "hooks" / "no-merge-unbuilt-bree.py"
spec = importlib.util.spec_from_file_location("_no_merge_unbuilt_bree", HOOK)
hook = importlib.util.module_from_spec(spec)
spec.loader.exec_module(hook)

URL = "https://github.com/GregHilston/toolbox/pull/9"
GREEN = [{"context": "build/bree", "state": "success"}]


def fake_gh(files, statuses, url=URL):
    def run(*args, cwd=None):
        if args[:2] == ("pr", "view"):
            return json.dumps({"headRefOid": "abc123", "url": url, "number": 9})
        if "--paginate" in args:
            return "\n".join(files)
        return json.dumps({"statuses": statuses})

    return run


class MergeTargets(unittest.TestCase):
    def test_finds_merge(self) -> None:
        cases = {
            "gh pr merge 9 --squash": [("", "9", "")],
            "gh pr merge --squash": [("", "", "")],
            "gh pr merge -R a/b 9": [("a/b", "9", "")],
            "gh pr merge 9 --repo=a/b": [("a/b", "9", "")],
            "gh pr merge -Ra/b 9": [("a/b", "9", "")],
            "gh pr merge -A me@x.y 9": [("", "9", "")],
            "cd x && gh pr merge 9 --auto": [("", "9", "x")],
            "gh pr merge 9 && cd x": [("", "9", "")],
            "bash -c 'gh pr merge 9'": [("", "9", "")],
            "sudo env X=1 gh pr merge 9": [("", "9", "")],
            "eval 'gh pr merge 9'": [("", "9", "")],
            "echo $(gh pr merge 9)": [("", "9", "")],
            "gh pr merge 9 'unterminated": [("", "", "")],
            "gh pr view 9": [],
            "echo gh pr merge 9": [],
            "git commit -m 'gh pr merge 9'": [],
        }
        for command, want in cases.items():
            with self.subTest(command=command):
                self.assertEqual(hook.merge_targets(command), want)


class Unbuilt(unittest.TestCase):
    def check(self, files, statuses, url=URL):
        with mock.patch.object(hook, "gh", fake_gh(files, statuses, url)):
            return hook.unbuilt("", "9")

    def test_bree_pr_without_status_blocks(self) -> None:
        self.assertEqual(self.check(["nixos/hosts/pcs/bree/default.nix"], []), "abc123")

    def test_flake_lock_blocks(self) -> None:
        bad = [{"context": "build/bree", "state": "failure"}]
        self.assertEqual(self.check(["nixos/flake.lock"], bad), "abc123")

    def test_green_status_passes(self) -> None:
        self.assertIsNone(self.check(["nixos/flake.lock"], GREEN))

    def test_irrelevant_paths_pass(self) -> None:
        files = [
            "nixos/CLAUDE.md", "nixos/modules/darwin/x.nix", "bin/x.sh", "nixos/justfile",
            "nixos/hosts/pcs/rohan/default.nix", "nixos/hosts/pcs/isengard/default.nix",
            "nixos/examples/x.nix", "nixos/scripts/eval-hosts.sh",
        ]  # fmt: skip
        self.assertIsNone(self.check(files, []))

    def test_other_repo_passes(self) -> None:
        self.assertIsNone(self.check(["nixos/flake.nix"], [], "https://github.com/a/b/pull/1"))


class Main(unittest.TestCase):
    def run_main(self, command, gh_fn, cwd=None):
        event = json.dumps({"tool_input": {"command": command}, "cwd": cwd})
        err = io.StringIO()
        with (
            mock.patch.object(hook, "gh", gh_fn),
            mock.patch("sys.stdin", io.StringIO(event)),
            redirect_stderr(err),
        ):
            return hook.main(), err.getvalue()

    def test_blocks_through_bash_c(self) -> None:
        code, err = self.run_main("bash -c 'gh pr merge 9'", fake_gh(["nixos/flake.nix"], []))
        self.assertEqual(code, 2)
        self.assertIn("build/bree", err)

    def test_passes_when_built(self) -> None:
        code, _ = self.run_main("gh pr merge 9", fake_gh(["nixos/flake.nix"], GREEN))
        self.assertEqual(code, 0)

    def test_repo_flag_reaches_gh(self) -> None:
        seen = []

        def spy(*args, **kw):
            seen.append(args)
            return fake_gh(["nixos/flake.nix"], [])(*args, **kw)

        code, _ = self.run_main("gh pr merge -R GregHilston/toolbox 9", spy)
        self.assertEqual(code, 2)
        self.assertIn("-R", seen[0])

    def test_foreign_repo_passes(self) -> None:
        gh_fn = fake_gh(["nixos/flake.nix"], [], "https://github.com/a/b/pull/9")
        code, _ = self.run_main("gh pr merge -R a/b 9", gh_fn)
        self.assertEqual(code, 0)

    def test_cwd_reaches_gh(self) -> None:
        cases = {
            ("gh pr merge 9", "/w/toolbox"): "/w/toolbox/",
            ("cd /w/other && gh pr merge 9", "/w/toolbox"): "/w/other",
            ("cd sub && gh pr merge 9", "/w/toolbox"): "/w/toolbox/sub",
            ('cd "$HOME/x" && gh pr merge 9', "/w"): os.path.expanduser("~/x"),
            ("cd /w && cd toolbox && gh pr merge 9", "/z"): "/w/toolbox",
        }
        for (command, cwd), want in cases.items():
            seen = []

            def spy(*args, cwd=None):
                seen.append(cwd)
                return fake_gh([], [])(*args)

            with self.subTest(command=command):
                self.run_main(command, spy, cwd)
                self.assertEqual(seen[0], want)

    def test_cwd_picks_the_repo(self) -> None:
        def by_cwd(*args, cwd=None):
            url = URL if cwd == "/w/toolbox" else "https://github.com/GregHilston/auto-factory/pull/9"
            return fake_gh(["nixos/flake.nix"], [], url)(*args)

        cases = {
            "cd /w/toolbox && gh pr merge 9": 2,
            "cd /w && cd toolbox && gh pr merge 9": 2,
            "cd /w/auto-factory && gh pr merge 9": 0,
        }
        for command, want in cases.items():
            with self.subTest(command=command):
                self.assertEqual(self.run_main(command, by_cwd, "/z")[0], want)

    def test_gh_error_fails_open_with_warning(self) -> None:
        def boom(*args, **kw):
            raise subprocess.CalledProcessError(1, "gh")

        code, err = self.run_main("gh pr merge 9", boom)
        self.assertEqual(code, 0)
        self.assertIn("allowing", err)

    def test_no_merge_passes(self) -> None:
        code, _ = self.run_main("ls", fake_gh(["nixos/flake.nix"], []))
        self.assertEqual(code, 0)


if __name__ == "__main__":
    unittest.main()
