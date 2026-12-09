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

  power = pkgs.writeShellScriptBin "hypr-power" ''
    choice=$(printf '%s\n' Lock "Log out" Reboot "Shut down" |
      ${pkgs.fuzzel}/bin/fuzzel --dmenu --prompt "power: " --lines 4) || exit 0
    case "$choice" in
      Lock) exec hyprlock ;;
      "Log out") exec ${pkgs.hyprland}/bin/hyprctl dispatch 'hl.dsp.exit()' ;;
      Reboot) exec systemctl reboot ;;
      "Shut down") exec systemctl poweroff ;;
    esac
  '';

  pinned = ["com.mitchellh.ghostty" "firefox" "discord" "slack" "steam"];

  barButton = icon: action: {
    inherit icon action;
    bg_color = "rgb(${c.base02})";
    fg_color = "rgb(${c.base05})";
    size = 14;
  };
in {
  home.packages = [keys power pkgs.nwg-dock-hyprland];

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
    modules-left = lib.mkMerge [(lib.mkBefore ["custom/apps"]) ["wlr/taskbar"]];
    modules-right = lib.mkMerge [(lib.mkBefore ["custom/keys"]) ["custom/power"]];
    "custom/apps" = {
      format = "Apps";
      on-click = "fuzzel";
      tooltip-format = "Open an app (Super+Space)";
    };
    "custom/keys" = {
      format = "Keys";
      on-click = "hypr-keys";
      tooltip-format = "Every shortcut (Super+/)";
    };
    "custom/power" = {
      format = "Power";
      on-click = "hypr-power";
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
