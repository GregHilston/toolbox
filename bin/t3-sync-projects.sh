#!/usr/bin/env bash
# Give every T3 Code server the same projects: each active project in ~/Git on one
# host is cloned over SSH and registered on the others, matched by folder name.
#
# Only ever adds, so removing a project for good means removing it on every host.
# T3 has no `project list`, so this reads its database: a T3 update can break that.
# An unreachable host is skipped; any failure exits 1, and a rerun is safe.
#
# Usage: t3-sync-projects.sh [host...]   (default: bree moria dungeon)
set -euo pipefail
IFS=$'\n\t'

if [ "${1:-}" = -h ]; then
  sed -n '2,/^[^#]/s/^# \{0,1\}//p' "$0"
  exit
fi

hosts=("$@")
[ $# -gt 0 ] || hosts=(bree moria dungeon)

# shellcheck disable=SC2016 # expands on the target host
common='
set -euo pipefail
IFS=$(printf "\n\t")
projects() {
  sqlite3 -readonly ~/.t3-server/userdata/statev2.sqlite \
    "select workspace_root from projection_projects where deleted_at is null $1"
}
'

# shellcheck disable=SC2016
list=$common'
roots=$(projects "and archived_at is null")
while read -r root; do
  [ -n "$root" ] || continue
  url=$(git -C "$root" remote get-url origin 2>/dev/null) || url=
  if [ -z "$url" ] || [ "${root%/*}" != "$HOME/Git" ]; then
    echo "  skipping $root: not a ~/Git repo with an origin" >&2
    continue
  fi
  # A URL login would reach every host.
  case $url in https://*@*)
    echo "  skipping $root: its origin URL holds a login" >&2
    continue ;;
  esac
  printf "%s\t%s\n" "${root##*/}" "${url/#https:\/\/github.com\//git@github.com:}"
done <<<"$roots"
'

# shellcheck disable=SC2016
add=$common'
export GIT_SSH_COMMAND="ssh -o BatchMode=yes"
have=$(projects "")
rc=0
while IFS=$(printf "\t") read -r name url; do
  dir=$HOME/Git/$name
  if grep -qxF -- "$dir" <<<"$have"; then continue; fi
  if [ ! -e "$dir" ]; then
    echo "  cloning $name"
    git clone -q "$url" "$dir" </dev/null || { echo "  FAILED to clone $name"; rc=1; continue; }
  fi
  if out=$(t3 project add --base-dir ~/.t3-server --title "$name" "$dir" </dev/null 2>&1); then
    echo "  added $name"
  else
    echo "  FAILED to add $name: $out"; rc=1
  fi
done
exit $rc
'

on() {
  if [ "$1" = "$(hostname -s)" ]; then
    bash -c "$2"
  else
    ssh -o BatchMode=yes -o ConnectTimeout=5 "$1" "bash -c $(printf %q "$2")"
  fi
}

rc=0
all=
reached=()
for host in "${hosts[@]}"; do
  echo "Hi, I'm $host. Reading my projects."
  if found=$(on "$host" "$list" </dev/null); then
    all+=$found$'\n'
    reached+=("$host")
  else
    echo "  FAILED: skipping $host"
    rc=1
  fi
done
[ ${#reached[@]} -gt 0 ] || exit 1
all=$(sort -u -t $'\t' -k1,1 <<<"$all" | sed '/^$/d')
[ -n "$all" ] || { echo "No projects to sync."; exit "$rc"; }

echo
echo "$(wc -l <<<"$all" | tr -d ' ') projects in all."
for host in "${reached[@]}"; do
  echo "Hi, I'm $host. Adding what I lack."
  on "$host" "$add" <<<"$all" || rc=1
done
[ "$rc" = 0 ] && echo "All in sync." || echo "Finished with failures, see above."
exit "$rc"
