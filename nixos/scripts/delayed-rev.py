#!/usr/bin/env -S uv run
# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""Print the newest commit on a GitHub branch that is at least N days old.

update-flake-lock takes the branch head, so a freshly poisoned nixpkgs commit
lands in the weekly PR within hours. CI passes this script's output to
`nix --override-input`, which leaves a lock entry that still tracks the branch.
Needs GH_TOKEN in CI (60 unauthenticated API calls an hour is plenty locally).

Usage: delayed-rev.py [--repo NixOS/nixpkgs] [--branch nixos-unstable] [--days 3]
Prints the rev on stdout and "rev date" context on stderr.
"""
from __future__ import annotations

import argparse
import json
import os
import sys
import urllib.request
from datetime import datetime, timedelta, timezone


def cutoff(now: datetime, days: int) -> str:
    return (now - timedelta(days=days)).strftime("%Y-%m-%dT%H:%M:%SZ")


def pick(commits: list[dict]) -> tuple[str, str]:
    if not commits:
        sys.exit("no commit old enough on that branch")
    return commits[0]["sha"], commits[0]["commit"]["committer"]["date"]


def fetch(repo: str, branch: str, until: str) -> list[dict]:
    url = f"https://api.github.com/repos/{repo}/commits?sha={branch}&until={until}&per_page=1"
    req = urllib.request.Request(url, headers={"Accept": "application/vnd.github+json"})
    if token := os.environ.get("GH_TOKEN"):
        req.add_header("Authorization", f"Bearer {token}")
    with urllib.request.urlopen(req, timeout=30) as resp:
        return json.load(resp)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--repo", default="NixOS/nixpkgs")
    ap.add_argument("--branch", default="nixos-unstable")
    ap.add_argument("--days", type=int, default=3)
    args = ap.parse_args()
    until = cutoff(datetime.now(timezone.utc), args.days)
    sha, date = pick(fetch(args.repo, args.branch, until))
    print(f"{args.repo}@{args.branch}: {sha} committed {date} (cutoff {until})", file=sys.stderr)
    print(sha)


if __name__ == "__main__":
    main()
