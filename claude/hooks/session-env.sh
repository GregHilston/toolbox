#!/usr/bin/env bash
# Give Claude Code's Bash tool the toolbox PATH.
#
# A SessionStart hook. Claude Code's shell snapshot ends by exporting its own
# PATH, which undoes ~/.zshenv. Claude Code runs $CLAUDE_ENV_FILE before
# every Bash command, after the snapshot, so the lines written here stick.
# No keys: pi-ask and friends read nixos/secrets/.env themselves.
set -euo pipefail
IFS=$'\n\t'

[[ -n "${CLAUDE_ENV_FILE:-}" ]] || exit 0
marker='# toolbox session env'
# resume and compact fire this again
grep -qsxF "$marker" "$CLAUDE_ENV_FILE" && exit 0

toolbox="${TOOLBOX_HOME:-$HOME/Git/toolbox}"
[[ -d "$toolbox/bin" ]] || exit 0
# Same set as .zshenv's bin/**/*(/N): no hidden dirs.
dirs=$(find "$toolbox/bin" \( -name '.*' -o -name __pycache__ \) -prune -o -type d -print | paste -sd: -)
lab="$HOME/Git/home-lab/bin"
if [[ -d "$lab" ]]; then dirs="$dirs:$lab"; fi

cat >> "$CLAUDE_ENV_FILE" <<EOF
$marker
export PATH="$toolbox/shims:\$PATH:$dirs"
EOF
