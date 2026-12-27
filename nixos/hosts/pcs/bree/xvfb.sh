#!/usr/bin/env bash
# Unnumbered, Xvfb steals the desktop's :0.
for arg in "$@"; do
  if [[ $arg =~ ^:[0-9]+$ ]]; then
    exec "$XVFB" "$@"
  fi
done
# exec keeps the PID, so numbers stay unique.
exec "$XVFB" ":$((1000 + $$ % 50000))" "$@"
