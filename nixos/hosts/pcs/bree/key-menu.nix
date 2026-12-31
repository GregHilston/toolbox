# Alt+Space, then one letter.
# Flat: submenus don't redraw (MaxVerevkin/wlr-which-key#41).
{config, ...}: let
  c = config.lib.stylix.colors.withHashtag;
  entry = key: desc: cmd: {inherit key desc cmd;};
  apps = [
    (entry "p" "1Password" "1password")
    (entry "f" "Firefox" "firefox")
    (entry "d" "Discord" "discord")
    (entry "s" "Slack" "slack")
    (entry "z" "Zed" "zeditor")
    (entry "o" "Obsidian" "obsidian")
    (entry "t" "T3 Code" "t3code-desktop")
    (entry "g" "Steam" "steam")
  ];
  actions = [
    (entry "n" "Do not disturb" "noctalia msg notification-dnd-toggle")
    (entry "a" "Sound settings" "noctalia msg panel-toggle control-center audio")
    (entry "w" "Wallpaper browser" "noctalia msg panel-toggle noctalia/wallhaven:browser")
    (entry "r" "Random wallpaper" "noctalia msg wallpaper-random")
    (entry "k" "Keep awake" "noctalia msg caffeine-toggle")
    (entry "l" "Night light" "noctalia msg nightlight-force-toggle")
  ];
in {
  programs.wlr-which-key = {
    enable = true;
    settings = {
      font = "${config.stylix.fonts.sansSerif.name} 13";
      background = "${c.base00}f0";
      color = c.base05;
      border = c.base0D;
      separator = "  ";
      border_width = 2;
      corner_r = 10;
      padding = 16;
      rows_per_column = builtins.length apps;
      column_padding = 32;
      anchor = "center";
      menu = apps ++ actions;
    };
  };
}
