# Hyprland training wheels: mouse-friendly extras while learning.
# Drop the import in ./home.nix to remove them all.
{
  config,
  lib,
  pkgs,
  ...
}: let
  c = config.lib.stylix.colors;

  # Modmask bits, from Hyprland's wl_seat modifiers.
  keys = pkgs.writeShellScriptBin "hypr-keys" ''
    ${pkgs.hyprland}/bin/hyprctl binds -j | ${pkgs.jq}/bin/jq -r '
      def mods($mask): [[1,"SHIFT"],[4,"CTRL"],[8,"ALT"],[64,"SUPER"]]
        | map(select(.[0] as $b | $mask | (. / $b | floor) % 2 == 1) | .[1]);
      .[] | select(.has_description)
        | (mods(.modmask) + [.key] | join(" + ")) + "    " + .description
    ' | ${pkgs.fuzzel}/bin/fuzzel --dmenu --prompt "keys: " --width 70 >/dev/null
  '';

  pinned = ["com.mitchellh.ghostty" "firefox" "discord" "slack" "steam"];

  barButton = icon: action: {
    inherit icon action;
    bg_color = "rgb(${c.base02})";
    fg_color = "rgb(${c.base05})";
    size = 14;
  };
  # One word, so any launcher can run it.
  logout = pkgs.writeShellScriptBin "hypr-logout" ''
    exec ${pkgs.hyprland}/bin/hyprctl dispatch 'hl.dsp.exit()'
  '';

  # Plain exec: its -wm hyprland uses pre-Lua dispatch syntax.
  startMenu = lib.concatStringsSep " " [
    "nwg-menu -va top -ha left -mt 8 -ml 8 -k"
    "-term ghostty -fm dolphin -cmd-lock hyprlock"
    "-cmd-logout hypr-logout"
  ];
in {
  home.packages = [keys logout pkgs.nwg-dock-hyprland pkgs.nwg-menu];

  programs.wlogout = {
    enable = true;
    layout = [
      {
        label = "lock";
        action = "hyprlock";
        text = "Lock";
        keybind = "l";
      }
      {
        label = "logout";
        action = "hypr-logout";
        text = "Log out";
        keybind = "e";
      }
      {
        label = "reboot";
        action = "systemctl reboot";
        text = "Reboot";
        keybind = "r";
      }
      {
        label = "shutdown";
        action = "systemctl poweroff";
        text = "Shut down";
        keybind = "s";
      }
    ];
  };

  # The dock rewrites this file when you pin or unpin.
  home.activation.seedDockPins = lib.hm.dag.entryAfter ["writeBoundary"] ''
    pins="$HOME/.cache/nwg-dock-pinned"
    [ -e "$pins" ] || run printf '%s\n' ${lib.escapeShellArgs pinned} >"$pins"
  '';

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
        on_double_click = "hyprctl dispatch 'hl.dsp.window.fullscreen({ mode = \"maximized\", action = \"toggle\" })'";
      };

      # Rightmost first.
      "plugin.hyprbars.add_button" = [
        (barButton "x" "hyprctl dispatch 'hl.dsp.window.close()'")
        (barButton "+" "hyprctl dispatch 'hl.dsp.window.fullscreen({ mode = \"maximized\", action = \"toggle\" })'")
      ];

      bind = [
        {_args = ["SUPER + slash" (lib.generators.mkLuaInline ''hl.dsp.exec_cmd("hypr-keys")'') {description = "show this list";}];}
        {_args = ["SUPER + space" (lib.generators.mkLuaInline ''hl.dsp.exec_cmd("fuzzel")'') {description = "open the app launcher";}];}
      ];

      on = [
        {
          _args = [
            "hyprland.start"
            (lib.generators.mkLuaInline ''
              function()
                hl.exec_cmd("nwg-dock-hyprland -d -o DP-1 -i 40 -c fuzzel")
              end'')
          ];
        }
      ];
    };
  };

  programs.waybar.settings.main = {
    modules-left = lib.mkMerge [(lib.mkBefore ["custom/apps" "custom/files"]) ["wlr/taskbar"]];
    modules-right = lib.mkMerge [(lib.mkBefore ["custom/keys"]) ["custom/power"]];
    "custom/apps" = {
      format = "Apps";
      on-click = startMenu;
      tooltip-format = "Start menu (Super+Space: quick search)";
    };
    "custom/files" = {
      format = "Files";
      on-click = "dolphin";
      tooltip-format = "File manager";
    };
    "custom/keys" = {
      format = "Keys";
      on-click = "hypr-keys";
      tooltip-format = "Every shortcut (Super+/)";
    };
    "custom/power" = {
      format = "Power";
      on-click = "wlogout -b 4";
      tooltip-format = "Lock, log out, reboot, shut down";
    };
    "wlr/taskbar" = {
      format = "{icon} {title:.24}";
      icon-size = 16;
      on-click = "activate";
      on-click-middle = "close";
      tooltip-format = "{title}";
    };
  };
}
