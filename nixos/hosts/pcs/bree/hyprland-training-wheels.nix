# Hyprland training wheels: window title bars (hyprbars) to move,
# maximize and close windows with the mouse.
# No minimize button: Hyprland has no minimize.
# Drop the import in ./home.nix to remove them.
{
  config,
  pkgs,
  ...
}: let
  c = config.lib.stylix.colors;
  maximize = "hyprctl dispatch 'hl.dsp.window.fullscreen({ mode = \"maximized\", action = \"toggle\" })'";
  button = icon: action: {
    inherit icon action;
    bg_color = "rgb(${c.base02})";
    fg_color = "rgb(${c.base05})";
    size = 14;
  };
in {
  wayland.windowManager.hyprland = {
    plugins = [
      (pkgs.hyprlandPlugins.hyprbars.overrideAttrs (old: {
        # Bar flickers with rounding + blur; drop once nixpkgs ships it.
        patches =
          (old.patches or [])
          ++ [
            (pkgs.fetchpatch {
              url = "https://github.com/hyprwm/hyprland-plugins/commit/2e03a09a92ba8b0adcd2840a69d84ffc2174b886.patch";
              relative = "hyprbars";
              hash = "sha256-0zj2U6rd70zrzLwigztQ/MuV4JWBDhuPGPKaPsGNB5g=";
            })
          ];
      }))
    ];

    settings = {
      config.plugin.hyprbars = {
        bar_height = 24;
        bar_color = "rgb(${c.base01})";
        "col.text" = "rgb(${c.base05})";
        bar_text_font = config.stylix.fonts.sansSerif.name;
        bar_text_size = 10;
        bar_buttons_alignment = "right";
        # Retitling (shells over ssh) flickered the bar.
        bar_title_enabled = false;
        on_double_click = maximize;
      };

      # Rightmost first.
      "plugin.hyprbars.add_button" = [
        (button "x" "hyprctl dispatch 'hl.dsp.window.close()'")
        (button "+" maximize)
      ];
    };
  };
}
