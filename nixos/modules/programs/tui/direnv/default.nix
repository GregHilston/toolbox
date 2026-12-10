# nixos/modules/programs/tui/direnv/default.nix
{
  config,
  vars,
  ...
}: {
  programs.direnv = {
    enable = true;
    nix-direnv.enable = true;
    # The `direnv hook zsh` eval lives in the portable dot/zsh/.zshrc (it works
    # on non-nix machines too; it prefers direnv-instant when present, see
    # hosts that enable programs.direnv-instant). `config.whitelist` below is real config — it
    # renders ~/.config/direnv/direnv.toml.
    #
    # Use the platform-correct home dir (config.home.homeDirectory): /home/<user>
    # on NixOS, /Users/<user> on Darwin. Hardcoding /Users/... meant the whitelist
    # never matched on NixOS, so direnv didn't auto-allow these repos there.
    config.whitelist.prefix = [
      "${config.home.homeDirectory}/${vars.paths.homeLab}"
      "${config.home.homeDirectory}/${vars.paths.toolbox}"
    ];
  };
}
