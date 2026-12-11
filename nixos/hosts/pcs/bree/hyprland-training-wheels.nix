# Hyprland training wheels: window title bars (hyprbars) to move,
# maximize and close windows with the mouse.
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
    plugins = [pkgs.hyprlandPlugins.hyprbars];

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
        (button "-" "hyprctl dispatch 'hl.dsp.window.move({ workspace = \"special:minimized\", follow = false })'")
      ];
    };
  };
}
