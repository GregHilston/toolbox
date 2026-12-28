#!/usr/bin/env bash
# aerospace-fix-stale-monitor.sh — Restart AeroSpace when it tiles for an unplugged screen.
#
# Since 0.22, swapping one screen for another keeps the old screen's size.
# Only a restart fixes it; AeroSpace restores its own layout.
# Delete this once https://github.com/nikitabobko/AeroSpace/pull/2405 ships.

set -euo pipefail
IFS=$'\n\t'

# Live screens against AeroSpace's cached ones.
is_stale() {
  local live cached
  live=$(aerospace list-monitors --format '%{monitor-name}' 2>/dev/null | sort -u) || return 1
  cached=$(aerospace list-workspaces --all --format '%{monitor-name}' 2>/dev/null | sort -u) || return 1
  [[ -n "$live" && -n "$cached" ]] || return 1
  [[ -n "$(comm -13 <(echo "$live") <(echo "$cached"))" ]]
}

# `just deploy` saved windows, restore pending.
deploying() {
  [[ -n "$(find "$HOME/.aerospace-windows.json" -mmin -60 2>/dev/null)" ]]
}

command -v aerospace &>/dev/null || exit 0
is_stale || exit 0
# Screens come and go while docking.
sleep "${SETTLE:-3}"
is_stale || exit 0
! deploying || exit 0

echo "$(date '+%F %T') stale monitor, restarting AeroSpace"
# SIGTERM: AeroSpace saves its layout first.
pkill -x AeroSpace || true
for _ in $(seq 20); do
  pgrep -xq AeroSpace || break
  sleep "${QUIT_POLL:-0.5}"
done
if pgrep -xq AeroSpace; then
  echo "$(date '+%F %T') AeroSpace did not quit, restart it by hand" >&2
  exit 1
fi
open -g -a AeroSpace
