#!/usr/bin/env bash
# Evaluate every host's system derivation; any evaluation warning fails.
# Also runs CI's Nix format check (alejandra) first, so a pass here passes CI.
# Usage: nixos/scripts/eval-hosts.sh [nixos|darwin]   (default: both)
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

kinds=${1:-"nixos darwin"}
log=$(mktemp)
trap 'rm -f "$log"' EXIT
failed=0

# CI builds treefmt (alejandra + statix + deadnix) on linux only; alejandra is
# the check that fails in practice and runs on darwin too.
nix_files=$(git ls-files -- '*.nix')
# shellcheck disable=SC2086
if ! nix run --inputs-from . nixpkgs#alejandra -- --check --quiet $nix_files >/dev/null 2>&1; then
  echo "FAIL format: run 'nix fmt .' in nixos/ and commit the result"
  # shellcheck disable=SC2086
  nix run --inputs-from . nixpkgs#alejandra -- --check $nix_files 2>&1 | grep -E '^(Failed|Requires formatting)' | head
  failed=1
else
  echo "ok   format"
fi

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
    # stylix's river module predates home-manager's river-classic rename.
    warnings=$(grep -E '^(evaluation warning|trace: warning):' "$log" | grep -v 'windowManager\.river\.settings' | sort -u)
    if [ -n "$warnings" ]; then
      echo "FAIL $h: warnings"; echo "$warnings"; failed=1
    else
      echo "ok   $h"
    fi
  done
done

exit $failed
