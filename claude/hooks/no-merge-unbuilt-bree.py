#!/usr/bin/env python3
"""PreToolUse hook: `gh pr merge` needs a bree build when the PR touches bree.

CI evaluates hosts on its own Nix, so it misses what bree's nix-daemon rejects
(2026-12-06). `host-build-check.sh` builds the head on bree and posts `build/bree`;
this blocks the merge until the head SHA carries a successful one. Only paths bree's
build reads count (BREE_READS). Non-toolbox PRs pass, and so does a gh failure, with
a warning: only a certain miss blocks. Exit 2 blocks the call.
See tests/test_no_merge_unbuilt_bree.py.
"""

import json
import os
import re
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from shell_words import commands  # noqa: E402

REPO = "GregHilston/toolbox"
CONTEXT = "build/bree"
BREE_READS = (
    "nixos/flake.nix",
    "nixos/flake.lock",
    "nixos/config/",
    "nixos/flake-modules/",
    "nixos/hosts/pcs/bree/",
    "nixos/modules/",
    "nixos/secrets/",
)
NOT_BREE = "nixos/modules/darwin/"
VALUE_FLAGS = {
    "-R", "--repo", "-b", "--body", "-F", "--body-file", "-t", "--subject",
    "-A", "--author-email", "--match-head-commit",
}  # fmt: skip


def merge_targets(command):
    """(repo or '', PR argument or '', `cd` dir or '') of each `gh pr merge`.

    A `cd` inside a subshell is treated as applying to the whole command.
    """
    simple, ok = commands(command, {"gh", "cd"})
    found, cd = [], ""
    for w in simple:
        if Path(w[0]).name == "cd":
            arg = next((a for a in w[1:] if not a.startswith("-")), "")
            cd = os.path.join(cd, os.path.expanduser(os.path.expandvars(arg)))
        elif [Path(w[0]).name, *w[1:3]] == ["gh", "pr", "merge"]:
            found.append((*_parse(w[3:]), cd))
    if not ok and not found and re.search(r"gh\s+pr\s+merge", command):
        found.append(("", "", ""))
    return list(dict.fromkeys(found))


def _parse(args):
    repo, positional, i = "", [], 0
    while i < len(args):
        arg = args[i]
        if arg in ("-R", "--repo") and i + 1 < len(args):
            repo, i = args[i + 1], i + 1
        elif arg.startswith("--repo="):
            repo = arg[7:]
        elif arg.startswith("-R") and not arg.startswith("--"):
            repo = arg[2:]
        elif arg in VALUE_FLAGS:
            i += 1
        elif not arg.startswith("-"):
            positional.append(arg)
        i += 1
    return repo, positional[0] if positional else ""


def touches_bree(paths):
    return any(p.startswith(BREE_READS) and not p.startswith(NOT_BREE) for p in paths)


def gh(*args, cwd=None):
    return subprocess.run(
        ["gh", *args], capture_output=True, text=True, timeout=60, check=True, cwd=cwd
    ).stdout


def unbuilt(repo, target, cwd=None):
    """The head SHA of a toolbox PR that touches bree without a green build, else None."""
    flags = ["-R", repo] if repo else []
    view = ["pr", "view", *([target] if target else []), *flags, "--json", "headRefOid,url,number"]
    pr = json.loads(gh(*view, cwd=cwd))
    if f"/{REPO}/" not in pr["url"]:
        return None
    paths = gh("api", "--paginate", f"repos/{REPO}/pulls/{pr['number']}/files", "--jq", ".[].filename").split()
    if not touches_bree(paths):
        return None
    sha = pr["headRefOid"]
    statuses = json.loads(gh("api", f"repos/{REPO}/commits/{sha}/status"))["statuses"]
    ok = any(s["context"] == CONTEXT and s["state"] == "success" for s in statuses)
    return None if ok else sha


def main():
    event = json.load(sys.stdin)
    command = (event.get("tool_input") or {}).get("command") or ""
    for repo, target, cd in merge_targets(command):
        # gh reads the repo from the cwd's remote
        cwd = os.path.join(event.get("cwd") or ".", cd)
        try:
            sha = unbuilt(repo, target, cwd)
        except (subprocess.SubprocessError, OSError, KeyError, ValueError) as err:
            print(f"no-merge-unbuilt-bree: could not check the PR ({err}); allowing", file=sys.stderr)
            continue
        if sha:
            print(
                f"Blocked: this PR touches bree and {sha[:9]} has no successful `{CONTEXT}` "
                f"status. Run `host-build-check.sh {target}` (builds on bree, posts the "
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
