#!/usr/bin/env bash
# Remove one linked git worktree whose work is safe on GitHub, then its local branch.
#
# Refuses a main checkout, a plain directory, a dirty tree, and a branch whose tip is
# neither an ancestor of origin/main nor the head of a merged PR (the head check keeps
# commits made after a squash merge from being lost). `git worktree remove` runs
# without --force, so it refuses modified or untracked files itself.
set -euo pipefail
IFS=$'\n\t'

die() { echo "wt-done: $*" >&2; exit 1; }

[ $# -eq 1 ] || die "usage: wt-done.sh <worktree>"
wt=$(realpath -e -- "$1" 2>/dev/null) || die "no such path: $1"
[ -f "$wt/.git" ] || die "not a linked worktree: $wt"
[ "$(git -C "$wt" rev-parse --show-toplevel)" = "$wt" ] || die "not a worktree root: $wt"

common=$(realpath -- "$(git -C "$wt" rev-parse --git-common-dir)")
[ "$(realpath -- "$(git -C "$wt" rev-parse --git-dir)")" != "$common" ] || die "main checkout: $wt"

list=$(git -C "$wt" worktree list --porcelain)
main=$(awk '/^worktree /{sub(/^worktree /,""); print; exit}' <<<"$list")
[ "$wt" != "$main" ] || die "main checkout: $wt"
entry=$(awk -v p="$wt" '$0=="worktree " p{f=1;next} /^worktree /{f=0} f' <<<"$list")
[ -n "$entry" ] || die "git does not list $wt as a worktree"

tip=$(git -C "$wt" rev-parse HEAD)
branch=$(git -C "$wt" symbolic-ref --quiet --short HEAD || true)

git -C "$wt" fetch --quiet origin main || true
merged=0
if git -C "$wt" merge-base --is-ancestor "$tip" origin/main 2>/dev/null; then
  merged=1
elif [ -n "$branch" ] && (cd "$wt" && gh pr list --head "$branch" --state merged \
    --json headRefOid --jq '.[].headRefOid') | grep -qx "$tip"; then
  merged=1
fi
[ "$merged" = 1 ] || die "not merged: ${branch:-detached HEAD} at ${tip:0:9}"

locked=0
if grep -q '^locked' <<<"$entry"; then
  locked=1
  git -C "$main" worktree unlock "$wt"
fi
if ! git -C "$main" worktree remove "$wt"; then
  [ "$locked" = 0 ] || git -C "$main" worktree lock "$wt"
  die "git refused to remove $wt"
fi
echo "removed $wt"

case "$branch" in
  "" | main | master) ;;
  *) git -C "$main" branch -D "$branch" ;;
esac
