"""The no-delete hook blocks an agent's deleting commands, and only those.

Runs the hook as Claude Code does: JSON on stdin, exit 2 to block.
"""

from __future__ import annotations

import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HOOK = Path(__file__).resolve().parent.parent / "claude" / "hooks" / "no-delete.py"

BLOCKED = [
    "rm -rf /dev/shm",
    "rm -rf /dev/shm/",
    "rm -rf /dev/shm/other",
    "rm -rf /dev/shm/agent-",
    "rm -rf /dev/shm/agent-a/",
    "rm -rf /dev/shm/agent-a/b",
    "rm -rf /dev/shm/agent-a/../x",
    "rm -rf /dev/shm/agent-*",
    "rm -rf /dev/shm/agent-$X",
    "rm -rf '/dev/shm/agent-a b'",
    "rm -rf /dev/shm/agent-a x",
    "rm -rf /dev/shm/agent-a; rm x",
    "rm -rf /dev/shm/agent-a && ls",
    "rm -rf /dev/shm/agent-a\nrm x",
    "rm\n-rf /dev/shm/agent-a",
    "rm -rf --no-preserve-root /dev/shm/agent-a",
    "/bin/rm -rf /dev/shm/agent-a",
    "sudo rm -rf /dev/shm/agent-a",
    "ssh bree rm -rf /dev/shm/agent-a",
    "rm -rf /dev/null",
    "rm x",
    "/bin/rm -Rf x",
    "rmdir d",
    "unlink f",
    "cd /tmp && rm -rf x",
    "bash a.sh; rm -rf /dev/null; mkdir -p d",
    "ls; rm -r x",
    "ls\nrm -rf x",
    "ls | xargs rm",
    "xargs -n 1 rm -rf",
    "FOO=1 rm x",
    "sudo rm x",
    "env rm x",
    "command rm x",
    "timeout 5 rm x",
    "nohup rm x &",
    "bash -c 'rm -rf x'",
    'bash -lc "rm -rf x"',
    "sh -xc 'rm -rf x'",
    'bash -c -- "rm -rf x"',
    "eval rm x",
    'echo "rm -rf x" | sh',
    "printf 'rm -rf x' | sh -s",
    "echo $(rm x)",
    "echo `rm x`",
    "cat <<E\n$(rm x)\nE",
    'echo "$(rm x)"',
    "(rm x)",
    "find . -delete",
    "find . -name a -exec rm {} +",
    "ssh dungeon 'rm -rf x'",
    "ssh -o ConnectTimeout=5 dungeon rm x",
    "git clean -fdx",
    "git -C /repo clean -f",
    "git worktree remove x",
    "git worktree prune",
    "git branch -D x",
    "git -C /r branch -d x",
    "git stash drop",
    "git reflog expire --all",
    "rsync -a --delete a b",
    "dd if=/dev/zero of=x",
    "shred x",
    "tools/worktree_gc.sh --remove",
    "worktree_gc.sh",
    "rm 'unbalanced",
    "git worktree remove /tmp/wt",
    "git -C /repo worktree remove --force /tmp/wt",
    "wt-done.sh /tmp/wt; rm -rf /tmp/wt",
]

ALLOWED = [
    "rm -r /dev/shm/agent-a",
    "rm -rf /dev/shm/agent-tmp.cmp_1 /dev/shm/agent-b",
    "wt-done.sh /home/u/Git/toolbox-wt-x",
    "~/Git/toolbox/bin/wt-done.sh /tmp/wt && git status",
    "ls -la",
    "cat > a.md <<'E'\nafter a stray `rm -rf /dev/null` here\nE\ngh issue list",
    "git commit -m 'never run `rm x` or $(rm y)'",
    'grep "rm -rf" install.sh',
    "rg 'rm -rf' .",
    "echo 'a; rm -rf /'",
    'git commit -m "docs: never rm a file"',
    "git commit -F - <<'E'\nfix: x\n\nrm x was wrong\nE",
    "cat > notes.md <<'EOF'\nrm -rf everything\nEOF\nls",
    "git status; git log -1",
    "git branch -a",
    "git worktree list",
    "git stash list",
    "firm x",
    "./rmx",
    "uv run pytest tests/test_rm.py",
    "find . -name '*.py'",
    "find . -exec grep rm {} +",
    "ssh dungeon 'docker ps'",
    "timeout 5 ls",
    "git log --format='%h it''s'",
    "curl 'https://x/#rm'; ls",
    "unbalanced 'quote",
]


def run(command: str) -> int:
    event = {"tool_name": "Bash", "tool_input": {"command": command}}
    return subprocess.run([sys.executable, str(HOOK)], input=json.dumps(event), text=True, capture_output=True).returncode


class TestNoDelete(unittest.TestCase):
    def test_deleting_commands_are_blocked(self):
        for command in BLOCKED:
            with self.subTest(command=command):
                self.assertEqual(run(command), 2)

    def test_everything_else_passes(self):
        for command in ALLOWED:
            with self.subTest(command=command):
                self.assertEqual(run(command), 0)

    def test_script_runs(self):
        with tempfile.TemporaryDirectory() as d:
            bad, good, comment, shebang = (f"{d}/{n}.sh" for n in ("bad", "good", "comment", "shebang"))
            Path(bad).write_text("echo hi\nrm -rf x\n")
            Path(good).write_text("grep 'rm -rf' x\n")
            Path(comment).write_text("# don't panic\nalias a=1  # don't\ndocker run --rm img\n")
            quoted, step, flagc = (f"{d}/{n}.sh" for n in ("quoted", "step", "flagc"))
            Path(quoted).write_text('echo "a # b"; rm -rf z\n')
            Path(step).write_text("echo \"Step # 1\"\ngrep \"rm -rf\" f\necho x # it's fine\n")
            Path(flagc).write_text("rm -rf z\n")
            leak = f"{d}/leak.sh"
            Path(leak).write_text("cat <<EOF\ndon\'t do it\nEOF\n# it\'s done\ngrep \"rm -rf\" log\n")
            esc, ansi = f"{d}/esc.sh", f"{d}/ansi.sh"
            Path(esc).write_text("echo a\\ #b; rm -rf z\n")
            Path(ansi).write_text("echo $\'a\\\'b # c\'; rm -rf z\n")
            cont = f"{d}/cont.sh"
            Path(cont).write_text("r\\\nm -rf y\n")
            Path(shebang).write_text("#!/bin/sh\n# do not rm\nls\n")
            blocked = [
                f"bash {bad}",
                f"sh -e {bad}",
                f"bash -o pipefail {bad}",
                f"bash {quoted}",
                f"bash {esc}",
                f"bash {cont}",
                f"bash {ansi}",
                f"bash +x {bad}",
                f"bash --rcfile x {bad}",
                f"bash {flagc} -c",
                f"source {bad}",
                f". {bad}",
                f"cd /tmp && bash {bad}",
                f"cat > {d}/new.sh <<'E'\nrm -rf x\nE\nbash {d}/new.sh",
            ]
            allowed = [
                f"bash {good}",
                f"bash {d}/missing.sh",
                f"bash -n {good}",
                f"source {comment}",
                f"bash {step}",
                f"bash {leak}",
                f"cat > {d}/f.sh <<\'E\'\n# don\'t\ngrep \"rm -rf\" f\nE\nbash {d}/f.sh",
                f"bash {shebang}",
                f"cat > {d}/new.sh <<'E'\nrm -rf x\nE\nls",
                f"{bad}",
            ]
            for command in blocked:
                with self.subTest(command=command):
                    self.assertEqual(run(command), 2)
            for command in allowed:
                with self.subTest(command=command):
                    self.assertEqual(run(command), 0)

    def test_worktree_block_names_wt_done(self):
        def stderr(command):
            event = {"tool_name": "Bash", "tool_input": {"command": command}}
            return subprocess.run([sys.executable, str(HOOK)], input=json.dumps(event), text=True, capture_output=True).stderr

        self.assertIn("wt-done.sh", stderr("git worktree remove /tmp/wt"))
        self.assertNotIn("wt-done.sh", stderr("rm -rf x"))

    def test_bad_input_passes(self):
        result = subprocess.run([sys.executable, str(HOOK)], input="not json", text=True, capture_output=True)
        self.assertEqual(result.returncode, 0)


if __name__ == "__main__":
    unittest.main()
