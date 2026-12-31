#!/usr/bin/env bash
# Hyprland's second socket survives losing the first.
socket=${SOCKET_DIR:-/tmp/.X11-unix}/X${DISPLAY#*:}
if [[ -S ${socket}_ && ! $socket -ef ${socket}_ ]]; then
  ln -f "${socket}_" "$socket"
  echo "restored $socket"
fi
