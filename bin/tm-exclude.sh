#!/usr/bin/env bash
# Exclude regenerable directories from Time Machine (macOS only).
#
# nix-darwin runs this as root daily and when it changes
# (nixos/modules/darwin/time-machine.nix), so new venvs get caught.
# Exclusions are sticky: an xattr on the item, which moves with it.
#
#   tm-exclude.sh --dry-run   list what would be excluded, change nothing
#   sudo tm-exclude.sh        apply now
#
# Undo one:  sudo tmutil removeexclusion <path>
#
# Docker's directory holds its volumes too: a database there is not backed up.

set -uo pipefail

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "tm-exclude.sh: macOS only (Time Machine)." >&2
  exit 1
fi

DRY_RUN=0
case "${1:-}" in
  --dry-run | -n) DRY_RUN=1 ;;
  "") ;;
  *)
    echo "Usage: tm-exclude.sh [--dry-run|-n]" >&2
    exit 2
    ;;
esac

paths=(
  # Model weights, all re-downloadable.
  "$HOME/Git/toolbox/dot/omlx/.omlx/models"
  "$HOME/Git/toolbox/dot/omlx/.omlx/cache"
  "$HOME/.omlx"
  "$HOME/.ollama"
  "$HOME/ComfyUI/models"
  "$HOME/Library/Application Support/Claude/vm_bundles"
  # Package and build caches.
  "$HOME/.cache"
  "$HOME/Library/Caches"
  "$HOME/.npm"
  "$HOME/.local/share/uv"
  "$HOME/go/pkg"
  "$HOME/.cargo/registry"
  "$HOME/.rustup"
  # Disk images and games.
  "$HOME/Library/Containers/com.docker.docker"
  "$HOME/Virtual Machines.localized"
  "$HOME/Library/Application Support/Steam/steamapps"
  /nix
)

# Per-project dependency dirs under ~/Git.
while IFS= read -r dir; do
  paths+=("$dir")
done < <(find "$HOME/Git" -maxdepth 5 -type d \
  \( -name node_modules -o -name .venv -o -name venv -o -name .direnv \) \
  -prune 2>/dev/null)

failed=0
for path in "${paths[@]}"; do
  [[ -e "$path" ]] || continue
  if tmutil isexcluded "$path" 2>/dev/null | grep -q '\[Excluded\]'; then
    continue
  fi
  if (( DRY_RUN )); then
    echo "would exclude  $path"
  elif tmutil addexclusion "$path"; then
    echo "excluded       $path"
  else
    echo "FAILED         $path" >&2
    failed=1
  fi
done
exit "$failed"
