set shell := ["zsh", "-cu"]

# Set up Claude Code symlinks (commands, skills, CLAUDE.md, settings, hooks, ccstatusline)
# for the current user, and install the pinned ccstatusline.
# Run this once on any non-Nix host (Nix hosts get this automatically via home-manager).
setup-claude:
    #!/usr/bin/env zsh
    set -eu
    sh claude/link.sh

    # Keep this pin in sync with ccstatuslineVersion in
    # nixos/modules/programs/tui/claude.nix (the source of truth for Nix hosts).
    ccstatusline_version="2.2.33"
    npm_prefix="$HOME/.npm-global"
    if command -v npm >/dev/null 2>&1; then
        installed="$(jq -r .version "$npm_prefix/lib/node_modules/ccstatusline/package.json" 2>/dev/null || true)"
        if [ ! -x "$npm_prefix/bin/ccstatusline" ] || [ "$installed" != "$ccstatusline_version" ]; then
            echo "Installing ccstatusline $ccstatusline_version into $npm_prefix..."
            npm install -g --prefix "$npm_prefix" "ccstatusline@$ccstatusline_version" \
                || echo "WARNING: ccstatusline install failed (offline?)." >&2
        fi
    else
        echo "WARNING: npm not found — skipping ccstatusline install; the status line will be blank." >&2
    fi

# Install the git hooks, rooted so `nix store gc` cannot delete them.
# Re-run after a flake.lock bump; a hook failing with
# "pre-commit: No such file or directory" means this was skipped.
hooks:
    cd nixos && nix develop --profile "$(git rev-parse --path-format=absolute --git-common-dir)/devshell-profile" --command true
    install -m 755 bin/post-checkout-precommit-link "$(git rev-parse --path-format=absolute --git-common-dir)/hooks/post-checkout"

# Run both test suites: the pi extensions (TypeScript, node --test) and the
# bin/ scripts (Python, stdlib unittest). Neither needs a build step or a
# dependency install.
test:
    #!/usr/bin/env zsh
    set -u
    repo="$(pwd)"; rc=0
    echo "== pi extensions =="
    ( cd "$repo/dot/pi" && node --test 'tests/*.test.ts' ) || rc=1
    echo "== bin/ scripts =="
    ( cd "$repo/tests" && python3 -m unittest discover -s . -p 'test_*.py' ) || rc=1
    exit $rc
