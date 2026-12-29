#!/usr/bin/env bash
# Exclude regenerable directories from Time Machine (macOS only).
#
# nix-darwin runs this as root daily and when it changes
# (nixos/modules/darwin/time-machine.nix), so new venvs get caught.
# Exclusions are sticky: an xattr on the item, which moves with it.
#
#   tm-exclude.sh --dry-run   list what would be excluded, change nothing
#   sudo launchctl kickstart system/org.nixos.tm-exclude   apply now
#
# A removed exclusion returns next run: drop it from the list too.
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
  "$HOME/.omlx/cache"
  "$HOME/.omlx/kv-cache"
  "$HOME/.omlx/drafters"
  "$HOME/.ollama/models"
  "$HOME/ComfyUI/models"
  "$HOME/ComfyUI/.venv"
  "$HOME/Git/Strata-data"
  "$HOME/mtplx-models"
  "$HOME/.mtplx/session-bank"
  "$HOME/qwen-image-bench/models"
  "$HOME/qwen-image-bench/dt"
  # Factory job scratch.
  "$HOME/.auto-factory/tmp"
  "$HOME/Library/Application Support/Claude/vm_bundles"
  # Package and build caches.
  "$HOME/.cache"
  "$HOME/Library/Caches"
  "$HOME/.npm"
  "$HOME/.local/share/uv/python"
  "$HOME/.local/share/uv/tools"
  "$HOME/Library/pnpm/store"
  "$HOME/go/pkg"
  "$HOME/.cargo/registry"
  "$HOME/.rustup"
  # Disk images and games.
  "$HOME/Library/Containers/com.docker.docker"
  "$HOME/Virtual Machines.localized"
  "$HOME/Library/Application Support/Steam/steamapps"
  # Logic Pro's sound library, from Apple.
  "/Library/Application Support/Logic"
)

# Per-project dependency dirs under ~/Git.
while IFS= read -r -d '' dir; do
  paths+=("$dir")
done < <(find "$HOME/Git" -maxdepth 5 -type d \
  \( -name node_modules -o -name .venv -o -name venv -o -name .direnv -o -name .godot \) \
  -prune -print0)

# Worktrees: their commits live in the main .git.
while IFS= read -r -d '' gitfile; do
  if grep -q '^gitdir: .*/worktrees/' "$gitfile"; then
    paths+=("${gitfile%/.git}")
  fi
done < <(find "$HOME/Git" -maxdepth 5 -name .git -type f -print0)

# What `tmutil addexclusion` writes; it takes 11 s a call.
xattr_name=com.apple.metadata:com_apple_backup_excludeItem
xattr_value=62706C69737430305F1011636F6D2E6170706C652E6261636B75706408000000000000010100000000000000010000000000000000000000000000001C

failed=0
for path in "${paths[@]}"; do
  [[ -e "$path" ]] || continue
  if tmutil isexcluded "$path" 2>/dev/null | grep -q '\[Excluded\]'; then
    continue
  fi
  if (( DRY_RUN )); then
    echo "would exclude  $path"
  elif xattr -wx "$xattr_name" "$xattr_value" "$path"; then
    echo "excluded       $path"
  else
    echo "FAILED         $path" >&2
    failed=1
  fi
done
# A volume: a sticky exclusion is undefined there.
if ! tmutil isexcluded /nix 2>/dev/null | grep -q '\[Excluded\]'; then
  if (( DRY_RUN )); then
    echo "would exclude  /nix (volume)"
  elif ! tmutil addexclusion -v /nix; then
    echo "FAILED         /nix" >&2
    failed=1
  fi
fi
exit "$failed"
