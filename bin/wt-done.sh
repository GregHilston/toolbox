#!/usr/bin/env bash
# Remove one linked git worktree whose work is safe on GitHub, then its local branch.
#
# Run by agents, so nothing the caller controls may vouch for "merged" or "clean":
# env, PATH and repo config are scrubbed or pinned, and the worktree must hold nothing
# git would not bring back (no untracked files, no ignored files except rebuildable dirs).
# "Merged" comes from GitHub's API only: repo config can fake any local fetch.
set -euo pipefail
IFS=$'\n\t'

TRUSTED_PATH="/run/current-system/sw/bin:/etc/profiles/per-user/${USER:-nobody}/bin:/opt/homebrew/bin:/usr/bin:/bin"
ORIGIN_RE='^(https://github\.com/|git@github\.com:)GregHilston/[A-Za-z0-9._-]+$'
PYC_RE='(^|/)__pycache__/[^/]+\.pyc$'
CACHE_RE='^(.*/)?(\.pytest_cache|\.ruff_cache|\.mypy_cache|\.import_linter_cache|\.verify)/'
WORKBENCH_RE='^workbench/(dist|test-results|screenshots|\.e2e)/'
GODOT_RE='^(.*/)?\.godot/'
DIST_RE='^dist/'
REVIEW_RE='-review-(v[0-9]+-)?([0-9]+)$'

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
# A paused rebase may hold autostashed edits.
[ ! -e "$gitdir/rebase-merge" ] && [ ! -e "$gitdir/rebase-apply" ] || die "rebase in progress: $wt"

# Explicit flags: repo config must not hide files or edits.
git_status() { git -c status.showUntrackedFiles=all -c core.fsmonitor=false -c core.untrackedCache=false -c core.checkStat=default -c core.trustctime=true -C "$wt" "$@"; }
# skip-worktree and assume-unchanged hide edits to tracked files.
hidden=$(git -C "$wt" ls-files -v | grep -E '^([a-z]|S) ' || true)
[ -z "$hidden" ] || die "hidden tracked edits:"$'\n'"$hidden"
# Listed once: node_modules holds thousands of files.
manifests=$'\n'$(git -C "$wt" -c core.quotePath=false ls-files -- '*package.json' '*project.godot')$'\n'
tracked() { [[ $manifests == *$'\n'"$1"$'\n'* ]]; }
left=""
# -z: git quotes names holding spaces.
while IFS= read -r -d '' line; do
  path=${line#!! }
  case "$line" in
    "!! "*) ;;
    *) left+="$line"$'\n'; continue ;;
  esac
  # Removing a link never touches its target; caches and the venv rebuild.
  [[ -L "$wt/$path" ]] && continue
  if [[ $path == .venv/* && -f "$wt/.venv/pyvenv.cfg" && ! -L "$wt/.venv" ]]; then continue; fi
  [[ $path =~ $PYC_RE ]] && continue
  if [[ $path =~ $CACHE_RE && -f "$wt/${BASH_REMATCH[0]}CACHEDIR.TAG" ]]; then continue; fi
  # Godot rebuilds .godot/ from a tracked project.godot.
  if [[ $path =~ $GODOT_RE ]] && tracked "${BASH_REMATCH[1]}project.godot"; then continue; fi
  # Exports rebuild from the build recipe.
  if [[ $path =~ $DIST_RE && ! -L "$wt/dist" ]]; then continue; fi
  # The outermost one: packages nest their own.
  owner=/$path
  owner=${owner%%/node_modules/*}/
  if [[ $owner != "/$path/" ]] && tracked "${owner#/}package.json"; then continue; fi
  if [[ $path =~ $WORKBENCH_RE ]] && tracked workbench/package.json; then continue; fi
  [[ $path == .coverage ]] && continue
  # Hexbound's agent-review.sh copies it from GitHub.
  [[ $path == .verify/context.md ]] && continue
  left+="$line"$'\n'
done < <(git_status status --porcelain -z --untracked-files=all --ignored)
# A failed status reads as an empty one.
wait "$!" || die "git status failed: $wt"
[ -z "$left" ] || die "not clean, would lose:"$'\n'"$left"

# Raw config value: ls-remote --get-url applies insteadOf rewrites.
url=$(git -C "$wt" config --get remote.origin.url)
[[ $url =~ $ORIGIN_RE ]] || die "origin is not a GregHilston GitHub repo: $url"
repo=${url##*[/:]}
repo=GregHilston/${repo%.git}

tip=$(git -C "$wt" rev-parse HEAD)
branch=$(git -C "$wt" symbolic-ref --quiet --short HEAD || true)

merged=0
compare=$(gh api "repos/$repo/compare/main...$tip" --jq .status 2>/dev/null || true)
case "$compare" in
  behind | identical) merged=1 ;;
esac
if [ "$merged" = 0 ] && [ -n "$branch" ] && gh pr list --repo "$repo" --head "$branch" --state merged \
    --json headRefOid --jq '.[].headRefOid' | grep -qx "$tip"; then
  merged=1
fi
if [ "$merged" = 0 ] && [ -z "$branch" ] \
    && gh api "repos/$repo/commits/$tip/pulls" --jq '.[] | select(.merged_at != null) | .head.sha' 2>/dev/null | grep -qx "$tip"; then
  merged=1
fi
# Rebasing drops reviewed commits from the PR.
if [ "$merged" = 0 ] && [ -z "$branch" ] && [[ $wt =~ $REVIEW_RE ]]; then
  pr=${BASH_REMATCH[2]}
  # Either status proves GitHub holds the commit.
  case "$compare" in
    ahead | diverged)
      [ "$(gh api "repos/$repo/pulls/$pr" --jq .merged 2>/dev/null || true)" != true ] || merged=1
      ;;
  esac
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
  # Refuses if the branch moved since the check.
  *) git -C "$main" update-ref -d "refs/heads/$branch" "$tip" && echo "deleted branch $branch (was ${tip:0:9})" ;;
esac
