"""scratch-sweep offers wt-done only idle linked worktrees."""

from __future__ import annotations

import os
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "nixos/modules/common/scratch-sweep.sh"
# Stub wt-done: logs, then removes.
STUB = r"""#!/usr/bin/env python3
import os, shutil, sys
log = os.environ["LOG"]
first = not os.path.exists(log)
open(log, "a").write(sys.argv[1] + "\n")
if first and os.environ.get("REFUSE_FIRST"):
    sys.exit("wt-done: not clean")
shutil.rmtree(sys.argv[1])
print("removed", sys.argv[1])
"""


def age(tree: Path) -> None:
    then = time.time() - 4 * 3600
    for path in [*tree.rglob("*"), tree]:
        os.utime(path, (then, then), follow_symlinks=False)


@unittest.skipUnless(sys.platform == "linux", "reads /proc")
class ScratchSweep(unittest.TestCase):
    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        d = Path(tmp.name).resolve()
        self.root = d / "agent"
        self.log = d / "log"
        self.stub = d / "wt-done"
        self.stub.write_text(STUB)
        self.stub.chmod(0o755)

    def tree(self, name: str) -> Path:
        wt = self.root / name
        (wt / "sub").mkdir(parents=True)
        (wt / ".git").write_text("gitdir: elsewhere\n")
        (wt / "sub/f").write_text("x\n")
        age(wt)
        return wt

    def sweep(self, **env: str) -> tuple[list[str], list[str]]:
        env = {**os.environ, "SCRATCH": str(self.root), "WT_DONE": str(self.stub), "LOG": str(self.log), **env}
        # writeShellApplication runs the script under these flags.
        out = subprocess.run(
            ["bash", "-euo", "pipefail", str(SCRIPT)], env=env, capture_output=True, text=True, check=True
        )
        offered = self.log.read_text().splitlines() if self.log.exists() else []
        return offered, out.stdout.splitlines()

    def test_idle_worktree_is_removed_with_one_line(self) -> None:
        wt = self.tree("task/wt")
        self.assertEqual(self.sweep(), ([str(wt)], [f"removed {wt}"]))

    def test_recently_changed_worktree_is_busy(self) -> None:
        (self.tree("task/wt") / "sub/f").write_text("y\n")
        self.assertEqual(self.sweep(), ([], []))

    def test_process_cwd_inside_is_busy(self) -> None:
        for where in ("", "sub"):
            wt = self.tree(f"task/wt{where}")
            proc = subprocess.Popen(["sleep", "60"], cwd=wt / where)
            self.addCleanup(proc.wait)
            self.addCleanup(proc.kill)
        self.assertEqual(self.sweep(), ([], []))

    def test_full_clone_and_node_modules_are_ignored(self) -> None:
        (self.root / "clone/.git").mkdir(parents=True)
        self.tree("clone/node_modules/dep")
        age(self.root)
        self.assertEqual(self.sweep(), ([], []))

    def test_refusal_does_not_stop_the_loop(self) -> None:
        trees = {str(self.tree("a")), str(self.tree("b"))}
        offered, lines = self.sweep(REFUSE_FIRST="1")
        self.assertEqual(set(offered), trees)
        self.assertEqual(lines, [f"removed {offered[1]}"])


if __name__ == "__main__":
    unittest.main()
