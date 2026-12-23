#!/usr/bin/env python3
"""PreToolUse hook: inside T3 Code, only T3 makes git worktrees.

T3 cleans up the worktrees it made itself once their PR merges; ones an agent
adds by hand pile up. Acts only when T3CODE_THREAD_ID is set and FX_ROLE is not
(factory runs manage their own). Blocks `git worktree add` in a Bash command,
EnterWorktree when it would create one, and the Agent tool with isolation
"worktree". A script that adds worktrees inside itself is not scanned, and
neither is an unparsable command. Exit 2 blocks the call and sends stderr to the
model. See tests/test_no_hand_made_worktrees.py.
"""

import json
import os
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from shell_words import commands, name_of  # noqa: E402

GIT_VALUE_FLAGS = {"-C", "-c", "--git-dir", "--work-tree", "--namespace"}
# `rtk proxy git ...` runs git.
TARGETS = {"git", "rtk"}
ADVICE = (
    "Blocked: inside T3, T3 makes worktrees (it cleans up only its own). Instead:\n"
    "- a helper in this repo: `delegate_task` with isolation \"worktree\".\n"
    "- work in another repo: `t3_thread_launch` with that `projectId` and "
    "workspaceStrategy {type: \"worktree\", baseRef: \"origin/main\", "
    "startFromOrigin: true}. `delegate_task` can't, T3 rejects another local project.\n"
    "- yourself: `t3_worktree_handoff`, last in the turn.\n"
    "- an old commit: `git show <rev>:<path>` or `git archive <rev>`."
)


def _adds_worktree(words):
    if name_of(words[0]) == "rtk":
        words = next((words[i:] for i, w in enumerate(words) if name_of(w) == "git"), [])
    if not words or name_of(words[0]) != "git":
        return False
    rest, i = words[1:], 0
    while i < len(rest) and rest[i].startswith("-"):
        i += 2 if rest[i] in GIT_VALUE_FLAGS else 1
    return rest[i : i + 2] == ["worktree", "add"]


def refusal(tool, tool_input):
    """Why this tool call makes a worktree, or None."""
    if tool == "Bash":
        simple, _ = commands(tool_input.get("command") or "", TARGETS)
        return "git worktree add" if any(_adds_worktree(w) for w in simple) else None
    if tool == "EnterWorktree":
        return None if tool_input.get("path") else "EnterWorktree"
    if tool in ("Agent", "Task"):
        return 'Agent isolation "worktree"' if tool_input.get("isolation") == "worktree" else None
    return None


def main():
    if not os.environ.get("T3CODE_THREAD_ID") or os.environ.get("FX_ROLE"):
        return 0
    event = json.load(sys.stdin)
    found = refusal(event.get("tool_name"), event.get("tool_input") or {})
    if found:
        print(f"{ADVICE}\n(blocked: {found})", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (json.JSONDecodeError, AttributeError):
        sys.exit(0)
