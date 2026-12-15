#!/usr/bin/env bash
# Serve each repo in a private list; restart any server that exits.
# Restart this to pick up list changes.
set -euo pipefail
IFS=$'\n\t'

list=${CLAUDE_RC_REPOS:-$HOME/Git/home-lab/claude-rc-repos}
logs=${CLAUDE_RC_LOGS:?}
here=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$logs"

while read -r repo; do
  [[ -z $repo || $repo == \#* ]] && continue
  (
    while :; do
      "$here/claude-rc.sh" "$repo" >>"$logs/$repo.log" 2>&1 || true
      sleep 30
    done
  ) &
done <"$list"
wait
