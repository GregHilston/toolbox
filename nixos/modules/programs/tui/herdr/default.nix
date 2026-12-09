# nixos/modules/programs/tui/herdr/default.nix
#
# Config only. The binary comes from Homebrew on Macs and systemPackages on
# NixOS. Config is stow-managed from dot/herdr and,
# for the desktop app, dot/herdr-app (+ herdr-app-linux keys).
{
  lib,
  pkgs,
  vars,
  ...
}: {
  home.activation.stowHerdr = lib.hm.dag.entryAfter ["writeBoundary"] ''
    DOTFILES="$HOME/${vars.paths.toolbox}/dot"
    if [ -d "$DOTFILES/herdr" ]; then
      cd "$DOTFILES"
      # --no-folding: Herdr keeps sockets, logs and session.json in
      # ~/.config/herdr, which must not land in this repo's working tree.
      ${pkgs.stow}/bin/stow -v --no-folding -t "$HOME" herdr 2>&1 \
        || echo "stow: conflict for herdr: remove ~/.config/herdr/config.toml then re-run home-manager"
    fi
    # Desktop app keys are cmd-based on Macs, ctrl-based elsewhere.
    if [ -d "$DOTFILES/herdr-app" ]; then
      cd "$DOTFILES"
      if [ "$(uname)" = Darwin ]; then
        ignore=
      else
        ignore='--ignore=keys\.json'
        keys="$HOME/.config/herdr-app/keys.json"
        # The app recreates a deleted keys.json at once: swap atomically.
        if [ ! -L "$keys" ] && [ -d "$HOME/.config/herdr-app" ]; then
          ln -sfn "$DOTFILES/herdr-app-linux/.config/herdr-app/keys.json" "$keys.new"
          mv -f "$keys.new" "$keys"
        fi
        ${pkgs.stow}/bin/stow -v --no-folding -t "$HOME" herdr-app-linux 2>&1 \
          || echo "stow: conflict for herdr-app-linux: replace ~/.config/herdr-app/keys.json then re-run home-manager"
      fi
      ${pkgs.stow}/bin/stow -v --no-folding $ignore -t "$HOME" herdr-app 2>&1 \
        || echo "stow: conflict for herdr-app: remove ~/.config/herdr-app/keys.json then re-run home-manager"
    fi
  '';
}
