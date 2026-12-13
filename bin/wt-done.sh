#!/usr/bin/env bash
# Remove one linked git worktree whose work is safe on GitHub, then its local branch.
#
# Run by agents, so nothing the caller controls may vouch for "merged" or "clean":
# env, PATH and repo config are scrubbed or pinned, and the worktree must hold nothing
# git would not bring back (no untracked files, no ignored files except rebuildable dirs).
# The merged check is HEAD on origin/main, or the head of a merged PR (squash merges).
set -euo pipefail
IFS=$'\n\t'

TRUSTED_PATH="/run/current-system/sw/bin:/etc/profiles/per-user/${USER:-nobody}/bin:/opt/homebrew/bin:/usr/bin:/bin"
ORIGIN_RE='^(https://github\.com/|git@github\.com:)GregHilston/[A-Za-z0-9._-]+$'
REBUILDABLE='^!! (.*/)?(\.venv|node_modules|__pycache__|\.direnv)/|^!! result(-[A-Za-z0-9_-]+)?$'

PATH=$TRUSTED_PATH
for name in $(compgen -e); do
  case "$name" in GH_CONFIG_DIR) ;; GIT_* | GH_* | GITHUB_*) unset "$name" ;; esac
done

die() { echo "wt-done: $*" >&2; exit 1; }

[ $# -eq 1 ] || die "usage: wt-done.sh <worktree>"
wt=$(cd -P -- "$1" 2>/dev/null && pwd -P) || die "no such directory: $1"
[ -f "$wt/.git" ] || die "not a linked worktree: $wt"
[ "$(git -C "$wt" rev-parse --show-toplevel)" = "$wt" ] || die "not a worktree root: $wt"

common=$(cd -P -- "$(git -C "$wt" rev-parse --git-common-dir)" && pwd -P)
gitdir=$(cd -P -- "$(git -C "$wt" rev-parse --git-dir)" && pwd -P)
[ "$gitdir" != "$common" ] || die "main checkout: $wt"
# A forged admin entry must not point git at an arbitrary directory.
[ "$(dirname "$gitdir")" = "$common/worktrees" ] || die "unexpected git dir: $gitdir"
[ "$(cat "$gitdir/gitdir")" = "$wt/.git" ] || die "admin entry does not point back at $wt"

list=$(git -C "$wt" worktree list --porcelain)
main=$(awk '/^worktree /{sub(/^worktree /,""); print; exit}' <<<"$list")
[ "$wt" != "$main" ] || die "main checkout: $wt"
entry=$(awk -v p="$wt" '$0=="worktree " p{f=1;next} /^worktree /{f=0} f' <<<"$list")
[ -n "$entry" ] || die "git does not list $wt as a worktree"

# Explicit flags: a status.showUntrackedFiles=no in config must not hide files.
left=$(git -c status.showUntrackedFiles=all -C "$wt" status --porcelain --untracked-files=all --ignored \
  | grep -Ev "$REBUILDABLE" || true)
[ -z "$left" ] || die "not clean, would lose:"$'\n'"$left"

url=$(git -C "$wt" ls-remote --get-url origin)
[[ $url =~ $ORIGIN_RE ]] || die "origin is not a GregHilston GitHub repo: $url"
repo=${url##*[/:]}
repo=GregHilston/${repo%.git}

tip=$(git -C "$wt" rev-parse HEAD)
branch=$(git -C "$wt" symbolic-ref --quiet --short HEAD || true)

git -C "$wt" fetch --quiet "$url" main || die "fetch failed"
merged=0
if git -C "$wt" merge-base --is-ancestor "$tip" FETCH_HEAD; then
  merged=1
elif [ -n "$branch" ] && gh pr list --repo "$repo" --head "$branch" --state merged \
    --json headRefOid --jq '.[].headRefOid' | grep -qx "$tip"; then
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
