#!/bin/sh
# Links Claude Code's config into this checkout. Run by `just setup-claude`
# and by home-manager (nixos/modules/programs/tui/claude.nix).
set -eu
repo="$(cd "$(dirname "$0")/.." && pwd)"

# Refresh a symlink, create a missing one, never clobber a real file.
link_repo() {
    if [ -L "$2" ]; then
        ln -sfn "$1" "$2"
        echo "Refreshed $2 -> $1"
    elif [ ! -e "$2" ]; then
        ln -s "$1" "$2"
        echo "Linked $2 -> $1"
    else
        echo "WARNING: $2 is a real file, not a symlink; leaving it untouched." >&2
        echo "  Move it into $1, delete the original, then re-run." >&2
    fi
}

mkdir -p "$HOME/.claude" "$HOME/.config/ccstatusline"
for name in commands skills CLAUDE.md settings.json hooks; do
    link_repo "$repo/claude/$name" "$HOME/.claude/$name"
done
# The ccstatusline TUI saves back to this file, so it stays a writable link.
link_repo "$repo/claude/statusline.json" "$HOME/.config/ccstatusline/settings.json"
