#!/usr/bin/env bash
# Usage: awake.sh [on|off|status]
# Switches moria's awake-on-ac daemon (nixos/modules/darwin/awake-on-ac.nix).
# on: never sleep on AC, even lid closed; Sleep greys out.
# off: sleep normally.
set -euo pipefail
IFS=$'\n\t'

flag="$HOME/.config/awake-on-ac/on"

case "${1:-status}" in
on)
  mkdir -p "$(dirname "$flag")"
  touch "$flag"
  ;;
off)
  rm -f "$flag"
  ;;
status) ;;
*)
  echo "usage: awake.sh [on|off|status]" >&2
  exit 2
  ;;
esac

sleep_state() {
  if /usr/bin/pmset -g | grep -q 'SleepDisabled[[:space:]]*1'; then
    echo disabled
  else
    echo allowed
  fi
}

if [ "${1:-status}" != status ]; then
  # launchd spaces daemon runs 10 s apart.
  want=allowed
  [ "$1" = on ] && /usr/bin/pmset -g batt | grep -q "'AC Power'" && want=disabled
  for _ in $(seq 15); do
    [ "$(sleep_state)" = "$want" ] && break
    sleep 1
  done
fi

[ -e "$flag" ] && echo "switch: on" || echo "switch: off"
echo "sleep: $(sleep_state)"
