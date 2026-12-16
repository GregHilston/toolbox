{
  config,
  inputs,
  lib,
  pkgs,
  ...
}: let
  opacity = 0.95;
  fontSize = 11;
in {
  options.custom.theme.scheme = lib.mkOption {
    type = lib.types.str;
    default = "gruvbox-dark-medium";
    description = "base16 scheme name from pkgs.base16-schemes.";
  };

  # It sets home-manager's renamed river option.
  config.home-manager.sharedModules = [
    {disabledModules = ["${inputs.stylix}/modules/river/hm.nix"];}
  ];

  config.stylix = {
    enable = true;
    # Stylix master lags nixpkgs' version bump.
    enableReleaseChecks = false;
    image = ./a-house-in-the-snow.png;
    polarity = "dark";
    base16Scheme = "${pkgs.base16-schemes}/share/themes/${config.custom.theme.scheme}.yaml";

    fonts = {
      # Set each font family individually
      serif = {
        package = pkgs.dejavu_fonts;
        name = "DejaVu Serif";
      };
      sansSerif = {
        package = pkgs.dejavu_fonts;
        name = "DejaVu Sans";
      };
      monospace = {
        # CHANGED: Use the new individual package for JetBrains Mono Nerd Font
        package = pkgs.nerd-fonts.jetbrains-mono; # This is the corrected line
        name = "JetBrainsMono Nerd Font Mono";
      };
      # Optionally, you can add emoji support
      # emoji = {
      #   package = pkgs.noto-fonts-emoji;
      #   name = "Noto Color Emoji";
      # };

      sizes = {
        applications = fontSize;
        desktop = fontSize;
        popups = fontSize;
        terminal = fontSize;
      };
    };

    opacity = {
      applications = opacity;
      terminal = opacity;
      desktop = opacity;
      popups = opacity;
    };
  };
}
