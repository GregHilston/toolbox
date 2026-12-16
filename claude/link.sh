#!/bin/sh
set -eu
repo="$(cd "$(dirname "$0")/.." && pwd)"

# Never clobber a real file.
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
for name in commands CLAUDE.md settings.json hooks; do
    link_repo "$repo/claude/$name" "$HOME/.claude/$name"
done
# Claude reads skills one level deep.
[ -L "$HOME/.claude/skills" ] && rm "$HOME/.claude/skills"
# Per-skill links keep synced/ out.
for dir in "$HOME/.claude/skills" "$HOME/.agents/skills"; do
    mkdir -p "$dir"
    for old in "$dir"/*; do
        if [ -L "$old" ] && [ ! -e "$old" ]; then rm "$old"; fi
    done
    for src in "$repo"/claude/skills/*/ "$HOME"/Git/home-lab/skills/*/; do
        if [ -d "$src" ]; then link_repo "${src%/}" "$dir/$(basename "$src")"; fi
    done
done
# The ccstatusline TUI saves back here.
link_repo "$repo/claude/statusline.json" "$HOME/.config/ccstatusline/settings.json"
