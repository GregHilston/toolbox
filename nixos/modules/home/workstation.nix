# The CLI/dev baseline shared by the NixOS and Darwin workstation profiles.
#
# rohan (the writerdeck) deliberately does NOT import this: it cherry-picks a
# few TUI modules and a short package list instead, so it stays clear of the
# heavier tools in basePackages.homePackages (go, duckdb, ffmpeg…) that
# have no business on a 2010 ThinkPad. That's why the identity layer lives in
# ./common.nix — rohan takes that and stops there.
{
  inputs,
  pkgs,
  vars,
  lib,
  ...
}: let
  basePackages = import ../../config/base-packages.nix pkgs;
in {
  imports = [
    ./common.nix
    ../programs/tui
    inputs.nix-index-database.homeModules.default
  ];

  # Its zsh hook: see programs/tui/zsh.
  programs.nix-index.enable = true;
  programs.nix-index-database.comma.enable = true;

  # nixpkgs config (overlays + allowUnfree) comes from the system via
  # home-manager.useGlobalPkgs (set in flake-modules/hosts.nix).
  home.packages =
    basePackages.homePackages
    ++ [pkgs.mosh]
    # crit: review agent plans and diffs in a browser
    ++ [inputs.crit.packages.${pkgs.stdenv.hostPlatform.system}.default];

  # Empty share_targets disables uploads to crit.md.
  # force: crit's atomic writes replace the link.
  home.file.".crit.config.json" = {
    force = true;
    text = builtins.toJSON {
      share_targets = [];
      no_update_check = true;
      no_integration_check = true;
    };
  };
  # GitHub-like reading; variables only, per crit's README.
  # Palettes set code bg to page bg; mix one apart.
  home.file.".crit/custom.css".text = ''
    :root {
      --crit-font-body: -apple-system, BlinkMacSystemFont, "Segoe UI", "Noto Sans", Helvetica, Arial, sans-serif;
    }
    :root[data-crit-palette] {
      --crit-editor-code-bg: color-mix(in srgb, var(--crit-palette-fg) 7%, var(--crit-palette-bg));
    }
  '';

  # Searxngr config — single source of truth is dot/searxngr-config, stowed on
  # both platforms so the two never drift. The binary itself is installed via
  # uv: automatically on NixOS (see ./default.nix), manually on Darwin via
  # ~/Git/toolbox/bin/setup-searxngr.sh.
  home.activation.stow-searxngr = lib.hm.dag.entryAfter ["writeBoundary"] ''
    if [ -d "$HOME/${vars.paths.toolbox}/dot/searxngr-config" ]; then
      ${pkgs.stow}/bin/stow -d "$HOME/${vars.paths.toolbox}/dot" -t "$HOME" searxngr-config 2>/dev/null || true
    fi
  '';

  custom = {
    nh = {
      enable = true;
      flake = vars.paths.nixosFlake;
    };
    yazi.enable = true;
  };
}
