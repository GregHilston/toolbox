#!/usr/bin/env bash
# Build a PR's head on bree and post the result as the `build/bree` commit status.
#
# CI evaluates every host on one Nix; bree's own nix-daemon can still fail the build
# (2026-12-06).
# `no-merge-unbuilt-bree.py` blocks `gh pr merge` until the head has this status.
set -euo pipefail
IFS=$'\n\t'

REPO=GregHilston/toolbox
HOST=bree
CONTEXT=build/$HOST

if [ "${1:-}" = -h ] || [ "${1:-}" = --help ]; then
  echo "usage: host-build-check.sh [PR-number|branch|url]   (default: current branch's PR)"
  exit 0
fi

# --repo pins the PR lookup to toolbox, whatever the cwd.
info=$(gh pr view ${1:+"$1"} --repo "$REPO" --json headRefOid,url --jq '[.headRefOid,.url]|join(" ")')
IFS=' ' read -r sha url <<<"$info"
[ -n "${sha:-}" ] || { echo "host-build-check: no PR head found" >&2; exit 2; }

# A fresh push can lag; bree could not fetch a SHA GitHub does not serve yet.
for _ in 1 2 3 4 5 6; do
  gh api "repos/$REPO/commits/$sha" --silent 2>/dev/null && break
  sleep 5
done
gh api "repos/$REPO/commits/$sha" --silent || { echo "host-build-check: $sha not on GitHub" >&2; exit 2; }

# Two sessions once built one SHA at once.
passed=$(gh api "repos/$REPO/commits/$sha/status" \
  --jq "[.statuses[] | select(.context == \"$CONTEXT\" and .state == \"success\")] | length")
if [ "$passed" != 0 ]; then
  echo "host-build-check: $sha already has $CONTEXT success"
  exit 0
fi

echo "==> building $sha on $HOST ($url)"

# ssh exits 255 when bree is unreachable; that says nothing about the build.
state=success
rc=0
# CI fails on evaluation warnings; so does this.
# A cached eval replays silently, skipping warnings.
# The lock runs one build at a time on bree.
cmd="flock /tmp/host-build-check.lock nixos-rebuild build --no-link --refresh --option eval-cache false --option abort-on-warn true --flake 'github:$REPO/$sha?dir=nixos#$HOST'"
if [ "$(hostname -s)" = "$HOST" ]; then
  bash -c "$cmd" || rc=$?
else
  ssh "$HOST" "$cmd" || rc=$?
fi
if [ "$rc" = 255 ]; then
  echo "host-build-check: ssh to $HOST failed; no status posted" >&2
  exit 2
elif [ "$rc" != 0 ]; then
  state=failure
fi

gh api "repos/$REPO/statuses/$sha" -f state="$state" -f context="$CONTEXT" \
  -f description="nixos-rebuild build on $HOST" --jq '"posted \(.context): \(.state)"'
[ "$state" = success ]
