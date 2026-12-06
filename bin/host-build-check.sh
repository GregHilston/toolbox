#!/usr/bin/env bash
# Build a PR's head on bree and post the result as the `build/bree` commit status.
#
# CI evaluates every host on one Nix; bree's own nix-daemon can still fail the build
# (2026-12-06). bree has no gh auth, so the status is posted from this machine.
# `no-merge-unbuilt-bree.py` blocks `gh pr merge` until the head has this status.
set -euo pipefail
IFS=$'\n\t'

REPO=GregHilston/toolbox
HOST=bree
CONTEXT=build/$HOST

if [ "${1:-}" = -h ] || [ "${1:-}" = --help ]; then
  echo "usage: host-build-check [PR-number|branch|url]   (default: current branch's PR)"
  exit 0
fi

# --repo pins the PR lookup to toolbox, whatever the cwd.
IFS=' ' read -r sha url < <(gh pr view ${1:+"$1"} --repo "$REPO" --json headRefOid,url --jq '[.headRefOid,.url]|join(" ")')
echo "==> building $sha on $HOST ($url)"

state=success
ssh "$HOST" "nixos-rebuild build --no-link --refresh --flake 'github:$REPO/$sha?dir=nixos#$HOST'" || state=failure

gh api "repos/$REPO/statuses/$sha" -f state="$state" -f context="$CONTEXT" \
  -f description="nixos-rebuild build on $HOST" --jq '"posted \(.context): \(.state)"'
[ "$state" = success ]
