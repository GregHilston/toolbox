# Hyprland session: AeroSpace keys on Alt, i3 app keys on Super.
# Everything starts from exec-once, never a systemd unit, so Plasma is untouched.
{
  config,
  lib,
  osConfig,
  pkgs,
  ...
}: let
  rice = osConfig.custom.riceSettings;
  c = config.lib.stylix.colors;
  animated = rice.animation > 0;
  workspaces = lib.range 1 9;
  ws = n: toString n;

  shot = pkgs.writeShellScriptBin "shot" ''
    # shot [full|area|window] [file|clip]
    dir="$HOME/Pictures/Screenshots"
    mkdir -p "$dir"
    case "''${1:-full}" in
      full) geom= ;;
      area) geom=$(${pkgs.slurp}/bin/slurp) || exit 0 ;;
      window) geom=$(${pkgs.hyprland}/bin/hyprctl activewindow -j |
        ${pkgs.jq}/bin/jq -r '"\(.at[0]),\(.at[1]) \(.size[0])x\(.size[1])"') ;;
    esac
    if [ "''${2:-file}" = clip ]; then
      ${pkgs.grim}/bin/grim ''${geom:+-g "$geom"} - | ${pkgs.wl-clipboard}/bin/wl-copy -t image/png
    else
      ${pkgs.grim}/bin/grim ''${geom:+-g "$geom"} "$dir/$(date +%F_%H-%M-%S).png"
    fi
  '';

  bindWs =
    lib.concatMap (n: [
      "ALT, ${ws n}, workspace, ${ws n}"
      "ALT SHIFT, ${ws n}, movetoworkspace, ${ws n}"
    ])
    workspaces;

  dirs = {
    h = "l";
    j = "d";
    k = "u";
    l = "r";
    left = "l";
    down = "d";
    up = "u";
    right = "r";
  };
  bindDirs = lib.concatLists (lib.mapAttrsToList (key: d: [
      "ALT, ${key}, movefocus, ${d}"
      "ALT SHIFT, ${key}, movewindow, ${d}"
    ])
    dirs);
in {
  home.packages = with pkgs; [
    shot
    grim
    slurp
    wl-clipboard
    cliphist
    swaybg
    mako
    hypridle
    brightnessctl
    playerctl
  ];

  # Stylix would start hyprpaper as a systemd unit that Plasma also triggers.
  stylix.targets.hyprland.hyprpaper.enable = false;

  wayland.windowManager.hyprland = {
    enable = true;
    configType = "hyprlang";
    package = null;
    portalPackage = null;
    settings = {
      "$term" = "ghostty";
      "$menu" = "fuzzel";

      monitor = ",preferred,auto,1";

      exec-once = [
        "swaybg -i ${config.stylix.image} -m fill"
        "waybar"
        "mako"
        "hypridle"
        "wl-paste --watch cliphist store"
      ];

      env = [
        "XCURSOR_SIZE,24"
        "__GLX_VENDOR_LIBRARY_NAME,nvidia"
      ];

      general = {
        gaps_in = rice.gap / 2;
        gaps_out = rice.gap;
        border_size =
          if rice.titlebar.border == "None"
          then 1
          else 2;
        layout = "dwindle";
      };

      decoration = {
        rounding = rice.rounding;
        blur.enabled = rice.blur;
        shadow.enabled = rice.rounding > 0;
      };

      animations = {
        enabled = animated;
        bezier = ["quick, 0.2, 0.9, 0.1, 1"];
        animation = [
          "windows, 1, 2, quick, popin 90%"
          "fade, 1, 2, quick"
          "workspaces, 1, 2, quick, slide"
        ];
      };

      dwindle.preserve_split = true;
      misc.disable_hyprland_logo = true;
      input = {
        kb_layout = "us";
        follow_mouse = 1;
      };

      bind =
        [
          # AeroSpace parity.
          "ALT, Return, exec, $term"
          "ALT SHIFT, q, killactive"
          "ALT, f, fullscreen"
          "ALT, slash, layoutmsg, togglesplit"
          "ALT, comma, togglegroup"
          "ALT, Tab, workspace, previous"
          "ALT SHIFT, Tab, movecurrentworkspacetomonitor, +1"
          "ALT SHIFT, semicolon, submap, service"
          # i3 app keys.
          "SUPER, Return, exec, $term"
          "SUPER, d, exec, $menu"
          "SUPER SHIFT, q, killactive"
          "SUPER SHIFT, space, togglefloating"
          "SUPER SHIFT, e, exit"
          "SUPER, x, exec, hyprlock"
          "SUPER, c, exec, cliphist list | fuzzel --dmenu | cliphist decode | wl-copy"
          # Screenshots, as in the i3 notes.
          ", Print, exec, shot full file"
          "SHIFT, Print, exec, shot area file"
          "SUPER, Print, exec, shot window file"
          "CTRL, Print, exec, shot full clip"
          "CTRL SHIFT, Print, exec, shot area clip"
          "CTRL SUPER, Print, exec, shot window clip"
        ]
        ++ bindWs
        ++ bindDirs;

      binde = [
        "ALT, minus, resizeactive, -50 0"
        "ALT, equal, resizeactive, 50 0"
        "ALT SHIFT, minus, resizeactive, 0 -50"
        "ALT SHIFT, equal, resizeactive, 0 50"
      ];

      bindel = [
        ", XF86AudioRaiseVolume, exec, wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+"
        ", XF86AudioLowerVolume, exec, wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"
      ];
      bindl = [
        ", XF86AudioMute, exec, wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"
        ", XF86AudioPlay, exec, playerctl play-pause"
        ", XF86AudioNext, exec, playerctl next"
        ", XF86AudioPrev, exec, playerctl previous"
      ];

      bindm = [
        "ALT, mouse:272, movewindow"
        "ALT, mouse:273, resizewindow"
      ];
    };

    # AeroSpace's service mode: f floats, esc leaves.
    extraConfig = ''
      submap = service
      bind = , f, togglefloating
      bind = , f, submap, reset
      bind = , escape, submap, reset
      submap = reset
    '';
  };

  programs = {
    fuzzel.enable = true;
    hyprlock.enable = true;
    waybar = {
      enable = true;
      settings.main = {
        layer = "top";
        position = "top";
        height = 30;
        margin-top = rice.gap;
        margin-left = rice.gap;
        margin-right = rice.gap;
        modules-left = ["hyprland/workspaces" "hyprland/window"];
        modules-center = ["clock"];
        modules-right = ["cpu" "memory" "pulseaudio" "tray"];
        "hyprland/window".max-length = 60;
        clock.format = "{:%a %d %b  %H:%M}";
        cpu.format = "cpu {usage}%";
        memory.format = "mem {used:0.1f}G";
        pulseaudio = {
          format = "vol {volume}%";
          on-click = "pavucontrol";
        };
      };
      style = ''
        window#waybar {
          border-radius: ${toString rice.rounding}px;
        }
        #workspaces button {
          padding: 0 8px;
          color: @base04;
          border-radius: ${toString rice.rounding}px;
        }
        #workspaces button.active {
          color: @base00;
          background: @base0D;
        }
        #cpu, #memory, #pulseaudio, #tray, #clock {
          padding: 0 10px;
        }
      '';
    };
  };

  xdg.configFile = {
    "hypr/hypridle.conf".text = ''
      listener {
        timeout = 600
        on-timeout = hyprlock
      }
    '';
    "mako/config".text = ''
      background-color=#${c.base01}
      text-color=#${c.base05}
      border-color=#${c.base0D}
      border-radius=${toString rice.rounding}
      default-timeout=5000
    '';
  };
}
