{
  config,
  lib,
  pkgs,
  vars,
  ...
}: let
  toolboxDir = "${config.home.homeDirectory}/${vars.paths.toolbox}";
  claudeDir = "${config.home.homeDirectory}/.claude";
  claudeBin = "${config.home.homeDirectory}/.local/bin/claude";

  # Single source of truth for the ccstatusline pin (bump here to upgrade).
  # https://github.com/sirmalloc/ccstatusline
  ccstatuslineVersion = "2.2.33";
  # A user-owned npm prefix, NOT the default one. A bare `npm i -g` resolves its
  # prefix from whichever node wins $PATH: /opt/homebrew on the Macs (writable)
  # but a read-only /nix/store path on NixOS hosts. An explicit prefix behaves
  # the same everywhere.
  npmPrefix = "${config.home.homeDirectory}/.npm-global";
  ccstatuslineBin = "${npmPrefix}/bin/ccstatusline";

  # Each must also be in settings.json enabledPlugins.
  claudePlugins = [
    {
      id = "crit@crit";
      repo = "tomasz-tomczyk/crit";
    }
  ];
in {
  # Declaratively symlink Claude Code user-level config from the toolbox repo so
  # any host that runs home-manager gets the same commands, skills, settings,
  # hooks and global CLAUDE.md. settings.json names the hook scripts by their
  # ~/.claude/hooks path.
  #
  # We use writable symlinks into the repo (not read-only /nix/store links) on
  # purpose: Claude Code writes back to settings.json at runtime (theme, survey
  # state, /config toggles). Runtime edits therefore show up as git diffs in the
  # toolbox repo, which can be committed or discarded.
  home.activation.claudeCodeSetup = lib.hm.dag.entryAfter ["writeBoundary"] ''
    mkdir -p "${claudeDir}"

    # link_repo SRC DST
    #   - DST is already a symlink   -> refresh it (safe, idempotent)
    #   - DST does not exist         -> create the symlink
    #   - DST is a real file/dir     -> refuse to clobber; warn loudly and skip.
    #     Migrate the real file into SRC, delete the original, then re-run.
    link_repo() {
      if [ -L "$2" ]; then
        ln -sfn "$1" "$2"
      elif [ ! -e "$2" ]; then
        ln -s "$1" "$2"
      else
        echo "WARNING: $2 is a real file, not a symlink — leaving it untouched." >&2
        echo "  To bring it under nix management, migrate it into:" >&2
        echo "    $1" >&2
        echo "  then delete the original and re-run home-manager." >&2
      fi
    }

    link_repo "${toolboxDir}/claude-commands"             "${claudeDir}/commands"
    link_repo "${toolboxDir}/skills"                      "${claudeDir}/skills"
    link_repo "${toolboxDir}/dot/claude/.claude/CLAUDE.md"     "${claudeDir}/CLAUDE.md"
    link_repo "${toolboxDir}/dot/claude/.claude/settings.json" "${claudeDir}/settings.json"
    link_repo "${toolboxDir}/dot/claude/.claude/hooks"         "${claudeDir}/hooks"

    # ccstatusline keeps its own config outside ~/.claude. Same writable-symlink
    # deal: its TUI saves back to this file, so tweaks land as git diffs.
    mkdir -p "${config.home.homeDirectory}/.config/ccstatusline"
    link_repo "${toolboxDir}/dot/ccstatusline/.config/ccstatusline/settings.json" "${config.home.homeDirectory}/.config/ccstatusline/settings.json"
  '';

  # Install the Claude Code CLI via Anthropic's official *native* installer —
  # NOT Homebrew. https://code.claude.com/docs/en/quickstart recommends the
  # native install (`curl -fsSL https://claude.ai/install.sh | bash`), which
  # drops a launcher at ~/.local/bin/claude (already on $PATH via dot/zsh/.zshrc)
  # pointing at ~/.local/share/claude/versions/<v>, and then self-updates in
  # place. So we only need to *bootstrap* it once per machine; thereafter Claude
  # keeps itself current and this step no-ops.
  #
  # Idempotent + non-fatal: skips when the launcher already exists, and never
  # fails activation if the network is down (just warns). The installer does not
  # edit shell rc files when ~/.local/bin is already on PATH (verified), so it
  # won't dirty the stow-managed ~/.zshrc.
  home.activation.claudeCodeInstall = lib.hm.dag.entryAfter ["writeBoundary"] ''
    # Activation PATH hides the nixpkgs claude on NixOS.
    if [ ! -x "${claudeBin}" ] && [ ! -x "/etc/profiles/per-user/$USER/bin/claude" ] && ! command -v claude >/dev/null 2>&1; then
      echo "Installing Claude Code via native installer (https://claude.ai/install.sh)…"
      ${pkgs.curl}/bin/curl -fsSL https://claude.ai/install.sh | ${pkgs.bash}/bin/bash \
        || echo "WARNING: Claude Code native install failed (offline?). Re-run later: curl -fsSL https://claude.ai/install.sh | bash" >&2
    fi
  '';

  # settings.json enables plugins but never installs them.
  home.activation.claudePluginsInstall = lib.hm.dag.entryAfter ["claudeCodeInstall" "claudeCodeSetup"] ''
    claude=""
    for c in "${claudeBin}" "/etc/profiles/per-user/$USER/bin/claude" "$HOME/.nix-profile/bin/claude"; do
      [ -x "$c" ] && claude="$c" && break
    done
    installed="${claudeDir}/plugins/installed_plugins.json"
    # Marketplaces are git clones; activation PATH lacks git.
    export PATH="${pkgs.git}/bin:$PATH"
    if [ -n "$claude" ]; then
      ${lib.concatMapStrings (p: ''
        if ! ${pkgs.jq}/bin/jq -e '.plugins["${p.id}"]' "$installed" >/dev/null 2>&1; then
          echo "Installing Claude Code plugin ${p.id}…"
          { "$claude" plugin marketplace add ${p.repo} && "$claude" plugin install ${p.id}; } >/dev/null \
            || echo "WARNING: plugin ${p.id} install failed (offline?). Re-run: claude plugin install ${p.id}" >&2
        fi
      '')
      claudePlugins}
    fi
  '';

  # ccstatusline renders the Claude Code status line (context used/total/%,
  # weekly quota, git state). It is an npm package with no nixpkgs derivation,
  # so we install it imperatively — same spirit as the `uv tool install` calls
  # elsewhere in this repo, and the curl|bash bootstrap directly above.
  #
  # Pinned rather than `npx ccstatusline@latest`: npx re-resolves the package on
  # every status line refresh. The installed launcher is a plain
  # `#!/usr/bin/env node` script, so node has to be on $PATH when Claude
  # renders: Homebrew's on the Macs, nodejs_22 in ../../home/default.nix on NixOS.
  #
  # Idempotent + non-fatal: compares the installed package.json version against
  # the pin, so bumping ccstatuslineVersion actually reinstalls, and a dead
  # network only warns.
  home.activation.ccstatuslineInstall = lib.hm.dag.entryAfter ["writeBoundary"] ''
    installed="$(${pkgs.jq}/bin/jq -r .version "${npmPrefix}/lib/node_modules/ccstatusline/package.json" 2>/dev/null || true)"
    if [ ! -x "${ccstatuslineBin}" ] || [ "$installed" != "${ccstatuslineVersion}" ]; then
      echo "Installing ccstatusline ${ccstatuslineVersion} into ${npmPrefix}…"
      PATH="${pkgs.nodejs_22}/bin:$PATH" ${pkgs.nodejs_22}/bin/npm install -g \
        --prefix "${npmPrefix}" "ccstatusline@${ccstatuslineVersion}" \
        || echo "WARNING: ccstatusline install failed (offline?). Re-run later: npm install -g --prefix ~/.npm-global ccstatusline@${ccstatuslineVersion}" >&2
    fi
  '';
}
