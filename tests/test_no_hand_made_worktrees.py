"""The no-hand-made-worktrees hook blocks worktree creation inside T3, and only that."""

from __future__ import annotations

import importlib.util
import json
import os
import subprocess
import sys
import unittest
from pathlib import Path

HOOK = Path(__file__).resolve().parent.parent / "claude" / "hooks" / "no-hand-made-worktrees.py"
spec = importlib.util.spec_from_file_location("_no_hand_made_worktrees", HOOK)
hook = importlib.util.module_from_spec(spec)
spec.loader.exec_module(hook)

BLOCKED = [
    "git worktree add ../wt",
    "git worktree add --detach /x/y origin/main",
    "git -C /repo worktree add /x/y",
    "git -c core.x=1 -C /repo worktree add /x/y",
    "git --git-dir=/r/.git worktree add /x",
    "cd /repo && git worktree add /x/y",
    "git fetch && git worktree add -b b /x origin/main",
    "FOO=1 git worktree add /x",
    "sudo -u greg git worktree add /x",
    "env -u X git worktree add /x",
    "timeout 60 git worktree add /x",
    "rtk proxy git worktree add /x",
    "bash -c 'git worktree add /x'",
    "eval 'git worktree add /x'",
    "echo `git worktree add /x`",
    'echo "$(git worktree add /x)"',
    "ls | xargs git worktree add",
    "git worktree \\\nadd /x",
    "rtk git worktree add /x",
    "cat <<'END-MSG' && git worktree add /x\nhi\nEND-MSG",
]

ALLOWED = [
    "git worktree list",
    "git worktree list --porcelain",
    "git -C /repo worktree list",
    "git worktree remove /x",
    "git worktree prune",
    "git worktree lock /x",
    "git status",
    "git commit -m 'never git worktree add by hand'",
    "echo git worktree add /x",
    "grep -rn 'git worktree add' docs",
    "cat > /tmp/n.md <<EOF\ngit worktree add /x\nEOF",
    "git commit -F - <<'EOF'\nuse git worktree add\nEOF",
    "bash bin/git-sync.py",
    "python3 review.py --worktree",
    "git add worktree add",
    "rtk proxy grep -e git worktree add",
    "rtk grep git worktree add",
    "timeout 5 grep git worktree add",
    "git commit -F - <<'END-MSG'\ngit worktree add /x\nEND-MSG",
    "cat <<EOF.x-1\ngit worktree add /x\nEOF.x-1",
]


def run(event, **env):
    base = {k: v for k, v in os.environ.items() if k not in ("T3CODE_THREAD_ID", "FX_ROLE")}
    return subprocess.run(
        [sys.executable, str(HOOK)], input=json.dumps(event), capture_output=True, text=True, env={**base, **env}
    )


def bash(command):
    return {"tool_name": "Bash", "tool_input": {"command": command}}


class Refusal(unittest.TestCase):
    def test_blocked(self) -> None:
        for command in BLOCKED:
            with self.subTest(command=command):
                self.assertIsNotNone(hook.refusal("Bash", {"command": command}))

    def test_allowed(self) -> None:
        for command in ALLOWED:
            with self.subTest(command=command):
                self.assertIsNone(hook.refusal("Bash", {"command": command}))

    def test_enter_worktree(self) -> None:
        self.assertIsNotNone(hook.refusal("EnterWorktree", {}))
        self.assertIsNotNone(hook.refusal("EnterWorktree", {"name": "x"}))
        self.assertIsNone(hook.refusal("EnterWorktree", {"path": "/x"}))

    def test_agent_isolation(self) -> None:
        self.assertIsNotNone(hook.refusal("Agent", {"isolation": "worktree", "prompt": "x"}))
        self.assertIsNone(hook.refusal("Agent", {"prompt": "x"}))
        self.assertIsNone(hook.refusal("Agent", {"isolation": "remote"}))

    def test_other_tools(self) -> None:
        self.assertIsNone(hook.refusal("Read", {"file_path": "git worktree add"}))


class Process(unittest.TestCase):
    def test_blocks_inside_t3(self) -> None:
        result = run(bash("git worktree add /x"), T3CODE_THREAD_ID="t")
        self.assertEqual(result.returncode, 2)
        for name in ("delegate_task", "t3_thread_launch", "t3_worktree_handoff", "git archive"):
            self.assertIn(name, result.stderr)

    def test_blocks_agent_and_enter_worktree_inside_t3(self) -> None:
        agent = {"tool_name": "Agent", "tool_input": {"isolation": "worktree"}}
        self.assertEqual(run(agent, T3CODE_THREAD_ID="t").returncode, 2)
        self.assertEqual(run({"tool_name": "EnterWorktree", "tool_input": {}}, T3CODE_THREAD_ID="t").returncode, 2)

    def test_allows_outside_t3(self) -> None:
        self.assertEqual(run(bash("git worktree add /x")).returncode, 0)

    def test_allows_factory_runs(self) -> None:
        self.assertEqual(run(bash("git worktree add /x"), T3CODE_THREAD_ID="t", FX_ROLE="builder").returncode, 0)

    def test_allows_list_inside_t3(self) -> None:
        self.assertEqual(run(bash("git worktree list"), T3CODE_THREAD_ID="t").returncode, 0)

    def test_bad_input_passes(self) -> None:
        result = subprocess.run(
            [sys.executable, str(HOOK)], input="nope", capture_output=True, text=True, env={**os.environ, "T3CODE_THREAD_ID": "t"}
        )
        self.assertEqual(result.returncode, 0)


if __name__ == "__main__":
    unittest.main()
