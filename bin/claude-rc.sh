#!/usr/bin/env bash
# Serve one ~/Git repo to the Claude app over Remote Control.
#
# nixos/modules/claude-rc.nix runs one per repo on each host, and
# bin/claude-rc-watchdog.py restarts any whose login dies. Each session
# the app spawns gets its own git worktree, except in the notes vault: its
# edits belong on main, not on a branch nobody merges.
set -euo pipefail
IFS=$'\n\t'

repo=${1:?usage: claude-rc.sh <repo under ~/Git>}

# launchd's PATH has none of these.
me=$(id -un)
export PATH="$HOME/.orbstack/bin:$HOME/.local/bin:/etc/profiles/per-user/$me/bin:/run/current-system/sw/bin:/opt/homebrew/bin:$PATH"

spawn=worktree
[[ $repo == notes ]] && spawn=same-dir

# Nothing runs direnv here. Not `direnv exec`: it also exports every secret.
[[ $repo == home-lab ]] && export COMPOSE_ENV_FILES=.env,secrets/.env

cd "$HOME/Git/$repo"
exec claude remote-control \
  --name "$(hostname -s)/$repo" \
  --spawn "$spawn" \
  --permission-mode "${CLAUDE_RC_PERMISSION_MODE:-auto}"
