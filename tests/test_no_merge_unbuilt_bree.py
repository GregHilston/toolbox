"""The merge hook blocks a bree-touching PR only when its head lacks a green build."""

from __future__ import annotations

import importlib.util
import unittest
from pathlib import Path
from unittest import mock

HOOK = Path(__file__).resolve().parent.parent / "dot" / "claude" / ".claude" / "hooks" / "no-merge-unbuilt-bree.py"
spec = importlib.util.spec_from_file_location("_no_merge_unbuilt_bree", HOOK)
hook = importlib.util.module_from_spec(spec)
spec.loader.exec_module(hook)

URL = "https://github.com/GregHilston/toolbox/pull/9"


def fake_gh(files, statuses, url=URL):
    def run(*args):
        if args[:2] == ("pr", "view"):
            return hook.json.dumps({"headRefOid": "abc123", "url": url, "files": [{"path": p} for p in files]})
        return hook.json.dumps({"statuses": statuses})

    return run


class MergeTarget(unittest.TestCase):
    def test_finds_merge(self) -> None:
        cases = {
            "gh pr merge 9 --squash": ["9"],
            "gh pr merge --squash": [""],
            "gh pr merge -R a/b 9": ["9"],
            "cd x && gh pr merge 9 --auto": ["9"],
            "gh pr view 9": [],
            "echo gh pr merge 9": [],
        }
        for command, want in cases.items():
            with self.subTest(command=command):
                self.assertEqual(hook.merge_target(command), want)


class Unbuilt(unittest.TestCase):
    def check(self, files, statuses, url=URL):
        with mock.patch.object(hook, "gh", fake_gh(files, statuses, url)):
            return hook.unbuilt("9")

    def test_bree_pr_without_status_blocks(self) -> None:
        self.assertEqual(self.check(["nixos/hosts/bree/default.nix"], []), "abc123")

    def test_failed_status_blocks(self) -> None:
        bad = [{"context": "build/bree", "state": "failure"}]
        self.assertEqual(self.check(["nixos/flake.lock"], bad), "abc123")

    def test_green_status_passes(self) -> None:
        ok = [{"context": "build/bree", "state": "success"}]
        self.assertIsNone(self.check(["nixos/flake.lock"], ok))

    def test_irrelevant_paths_pass(self) -> None:
        files = ["nixos/CLAUDE.md", "nixos/modules/darwin/x.nix", "bin/x.sh"]
        self.assertIsNone(self.check(files, []))

    def test_other_repo_passes(self) -> None:
        self.assertIsNone(self.check(["nixos/x.nix"], [], "https://github.com/a/b/pull/1"))


if __name__ == "__main__":
    unittest.main()
