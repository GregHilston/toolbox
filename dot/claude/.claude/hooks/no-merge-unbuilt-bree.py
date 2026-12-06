#!/usr/bin/env python3
"""PreToolUse hook: `gh pr merge` needs a bree build when the PR touches bree.

CI evaluates hosts on its own Nix, so it misses what bree's nix-daemon rejects
(2026-12-06). `host-build-check` builds the head on bree and posts `build/bree`;
this blocks the merge until the head SHA carries a successful one. Docs, macOS-only
dirs and non-toolbox repos pass. A gh failure passes: only a certain miss blocks.
Exit 2 blocks the call. See tests/test_no_merge_unbuilt_bree.py.
"""

import json
import shlex
import subprocess
import sys

REPO = "GregHilston/toolbox"
CONTEXT = "build/bree"
NOT_BREE = ("nixos/modules/darwin/", "nixos/hosts/macs/", "nixos/hosts/vms/", "nixos/docs/")
SEPARATORS = set(";&|()\n")
VALUE_FLAGS = {"-R", "--repo", "-b", "--body", "-F", "--body-file", "-t", "--subject", "--match-head-commit"}


def merge_target(command):
    """The PR argument ('' for none) of each `gh pr merge` in `command`."""
    lexer = shlex.shlex(command, posix=True, punctuation_chars=";&|()\n")
    lexer.commenters = ""
    lexer.whitespace = " \t\r"
    lexer.whitespace_split = True
    try:
        tokens = list(lexer)
    except ValueError:
        return []
    found, words = [], []
    for token in [*tokens, ";"]:
        if token and set(token) <= SEPARATORS:
            if words[:3] == ["gh", "pr", "merge"]:
                args, positional, i = words[3:], [], 0
                while i < len(args):
                    if args[i] in VALUE_FLAGS:
                        i += 1
                    elif not args[i].startswith("-"):
                        positional.append(args[i])
                    i += 1
                found.append(positional[0] if positional else "")
            words = []
        else:
            words.append(token)
    return found


def touches_bree(paths):
    return any(
        p.startswith("nixos/") and not p.endswith(".md") and not p.startswith(NOT_BREE)
        for p in paths
    )


def gh(*args):
    return subprocess.run(["gh", *args], capture_output=True, text=True, timeout=30, check=True).stdout


def unbuilt(target):
    """The head SHA of a toolbox PR that touches bree without a green build, else None."""
    pr = json.loads(gh("pr", "view", *([target] if target else []), "--json", "headRefOid,url,files"))
    if f"/{REPO}/" not in pr["url"] or not touches_bree(f["path"] for f in pr["files"]):
        return None
    sha = pr["headRefOid"]
    statuses = json.loads(gh("api", f"repos/{REPO}/commits/{sha}/status"))["statuses"]
    ok = any(s["context"] == CONTEXT and s["state"] == "success" for s in statuses)
    return None if ok else sha


def main():
    event = json.load(sys.stdin)
    for target in merge_target((event.get("tool_input") or {}).get("command") or ""):
        try:
            sha = unbuilt(target)
        except (subprocess.SubprocessError, OSError, KeyError, ValueError):
            continue
        if sha:
            print(
                f"Blocked: this PR touches bree and {sha[:9]} has no successful `{CONTEXT}` "
                f"status. Run `host-build-check {target}` (builds on bree, posts the "
                "status), then merge.",
                file=sys.stderr,
            )
            return 2
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (json.JSONDecodeError, AttributeError):
        sys.exit(0)
