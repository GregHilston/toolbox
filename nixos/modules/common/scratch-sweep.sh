#!/usr/bin/env bash
# Offers idle scratch worktrees to wt-done.
root=${SCRATCH:-/tmp/agent}

idle() {
  local recent cwds
  # A tree find can't read stays.
  recent=$(find "$1" -mmin -180 -print -quit) || return 1
  [ -z "$recent" ] || return 1
  # Not readlink: uutils stops at foreign processes.
  cwds=$(find /proc/[0-9]*/cwd -maxdepth 0 -printf '%l/\n' 2>/dev/null) || true
  [[ $'\n'$cwds != *$'\n'"$1"/* ]]
}

# A linked worktree's .git is a file.
while IFS= read -r -d '' dotgit; do
  wt=${dotgit%/.git}
  idle "$wt" || continue
  # Refusals are normal.
  "$WT_DONE" "$wt" </dev/null >/dev/null 2>&1 || true
  [ -e "$wt" ] || echo "removed $wt"
done < <(find "$root" -maxdepth 4 \( -name node_modules -o -type d -name .git \) -prune \
  -o -type f -name .git -print0)
