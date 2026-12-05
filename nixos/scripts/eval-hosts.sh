#!/usr/bin/env bash
# Evaluate every host's system derivation; any evaluation warning fails.
# Usage: nixos/scripts/eval-hosts.sh [nixos|darwin]   (default: both)
set -uo pipefail
cd "$(dirname "$0")/.."

kinds=${1:-"nixos darwin"}
log=$(mktemp)
trap 'rm -f "$log"' EXIT
failed=0

for kind in $kinds; do
  case $kind in
    nixos) attr=nixosConfigurations; path=config.system.build.toplevel.drvPath ;;
    darwin) attr=darwinConfigurations; path=system.drvPath ;;
    *) echo "unknown kind: $kind" >&2; exit 2 ;;
  esac
  hosts=$(nix eval ".#$attr" --raw --apply 'x: toString (builtins.attrNames x)') || exit 1
  for h in $hosts; do
    if ! nix eval --raw ".#$attr.$h.$path" >/dev/null 2>"$log"; then
      echo "FAIL $h: evaluation error"; cat "$log"; failed=1; continue
    fi
    # Nix prints the same warning once per evaluation pass.
    warnings=$(grep -E '^(evaluation warning|trace: warning):' "$log" | sort -u)
    if [ -n "$warnings" ]; then
      echo "FAIL $h: warnings"; echo "$warnings"; failed=1
    else
      echo "ok   $h"
    fi
  done
done

exit $failed
