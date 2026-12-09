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
  ws = toString;
  # AeroSpace layout: 1-2 left, 3-7 middle, 8-9 right.
  monitorOf = n:
    if n <= 2
    then "DP-3"
    else if n <= 7
    then "DP-1"
    else "DP-2";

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

  inherit (lib.generators) mkLuaInline;
  dsp = mkLuaInline;
  # The description feeds the key cheat sheet.
  describe = dispatcher: lib.removePrefix "hl.dsp." dispatcher;
  bindWith = keys: dispatcher: opts: {_args = [keys (dsp dispatcher) ({description = describe dispatcher;} // opts)];};
  bind = keys: dispatcher: bindWith keys dispatcher {};
  exec = keys: cmd: bindWith keys "hl.dsp.exec_cmd(${builtins.toJSON cmd})" {description = "run ${cmd}";};

  bindWs =
    lib.concatMap (n: [
      (bind "ALT + ${ws n}" "hl.dsp.focus({ workspace = ${ws n} })")
      (bind "ALT + SHIFT + ${ws n}" "hl.dsp.window.move({ workspace = ${ws n} })")
    ])
    workspaces;

  dirs = {
    h = "left";
    j = "down";
    k = "up";
    l = "right";
    left = "left";
    down = "down";
    up = "up";
    right = "right";
  };
  bindDirs = lib.concatLists (lib.mapAttrsToList (key: d: [
      (bind "ALT + ${key}" "hl.dsp.focus({ direction = \"${d}\" })")
      (bind "ALT + SHIFT + ${key}" "hl.dsp.window.move({ direction = \"${d}\" })")
    ])
    dirs);

  resize = keys: x: y:
    bindWith keys "hl.dsp.window.resize({ x = ${ws x}, y = ${ws y}, relative = true })" {repeating = true;};
  volume = key: cmd:
    bindWith key "hl.dsp.exec_cmd(${builtins.toJSON cmd})" {
      locked = true;
      repeating = true;
    };
  locked = key: cmd: bindWith key "hl.dsp.exec_cmd(${builtins.toJSON cmd})" {locked = true;};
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
    configType = "lua";
    package = null;
    portalPackage = null;
    settings = {
      # KDE's layout: portrait, landscape, portrait.
      monitor = [
        {
          output = "DP-3";
          mode = "1920x1080@144";
          position = "0x0";
          transform = 1;
        }
        {
          output = "DP-1";
          mode = "2560x1440@144";
          position = "1080x0";
        }
        {
          output = "DP-2";
          mode = "1920x1080@144";
          position = "3640x0";
          transform = 3;
        }
      ];

      workspace_rule =
        map (n: {
          workspace = ws n;
          monitor = monitorOf n;
          persistent = true;
          default = builtins.elem n [1 3 8];
        })
        workspaces;

      env = [
        {_args = ["XCURSOR_SIZE" "24"];}
        {_args = ["__GLX_VENDOR_LIBRARY_NAME" "nvidia"];}
      ];

      config = {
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
          inherit (rice) rounding;
          blur.enabled = rice.blur;
          shadow.enabled = rice.rounding > 0;
        };
        animations.enabled = animated;
        dwindle.preserve_split = true;
        input = {
          kb_layout = "us";
          follow_mouse = 1;
          repeat_delay = 250;
          repeat_rate = 40;
        };
        misc = {
          disable_hyprland_logo = true;
          key_press_enables_dpms = true;
          mouse_move_enables_dpms = true;
        };
      };

      curve = {
        _args = [
          "quick"
          {
            type = "bezier";
            points = [[0.2 0.9] [0.1 1]];
          }
        ];
      };
      animation = [
        {
          leaf = "windows";
          enabled = true;
          speed = 2;
          bezier = "quick";
          style = "popin 90%";
        }
        {
          leaf = "fade";
          enabled = true;
          speed = 2;
          bezier = "quick";
        }
        {
          leaf = "workspaces";
          enabled = true;
          speed = 2;
          bezier = "quick";
          style = "slide";
        }
      ];

      on = [
        {
          _args = [
            "hyprland.start"
            (dsp ''
              function()
                ${lib.concatMapStringsSep "\n  " (c: "hl.exec_cmd(${builtins.toJSON c})") [
                "swaybg -i ${config.stylix.image} -m fill"
                "waybar"
                "mako"
                "hypridle"
                "${pkgs.hyprpolkitagent}/libexec/hyprpolkitagent"
                # gh's token lives in the wallet.
                "kwalletd6"
                "wl-paste --watch cliphist store"
              ]}
              end'')
          ];
        }
      ];

      bind =
        [
          # AeroSpace parity.
          (exec "ALT + Return" "ghostty")
          (bind "ALT + SHIFT + q" "hl.dsp.window.close()")
          (bind "ALT + f" "hl.dsp.window.fullscreen()")
          (bind "ALT + slash" "hl.dsp.layout(\"togglesplit\")")
          (bind "ALT + comma" "hl.dsp.group.toggle()")
          (bind "ALT + Tab" "hl.dsp.focus({ workspace = \"previous\" })")
          (bind "ALT + SHIFT + Tab" "hl.dsp.workspace.move({ monitor = \"+1\" })")
          (bind "ALT + SHIFT + semicolon" "hl.dsp.submap(\"service\")")
          # i3 app keys.
          (exec "SUPER + Return" "ghostty")
          (exec "SUPER + d" "fuzzel")
          (bind "SUPER + SHIFT + q" "hl.dsp.window.close()")
          (bind "SUPER + SHIFT + space" "hl.dsp.window.float({ action = \"toggle\" })")
          (bind "SUPER + SHIFT + e" "hl.dsp.exit()")
          (exec "SUPER + x" "hyprlock")
          (exec "SUPER + c" "cliphist list | fuzzel --dmenu | cliphist decode | wl-copy")
          # Caps Lock arrives as F18 (keyd).
          (exec "F18" "fluidvoice-linux --toggle")
          (exec "SHIFT + F18" "fluidvoice-linux --toggle-ai")
          # Screenshots, as in the i3 notes.
          (exec "Print" "shot full file")
          (exec "SHIFT + Print" "shot area file")
          (exec "SUPER + Print" "shot window file")
          (exec "CTRL + Print" "shot full clip")
          (exec "CTRL + SHIFT + Print" "shot area clip")
          (exec "CTRL + SUPER + Print" "shot window clip")
          (resize "ALT + minus" (-50) 0)
          (resize "ALT + equal" 50 0)
          (resize "ALT + SHIFT + minus" 0 (-50))
          (resize "ALT + SHIFT + equal" 0 50)
          (volume "XF86AudioRaiseVolume" "wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+")
          (volume "XF86AudioLowerVolume" "wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-")
          (locked "XF86AudioMute" "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle")
          (locked "XF86AudioPlay" "playerctl play-pause")
          (locked "XF86AudioNext" "playerctl next")
          (locked "XF86AudioPrev" "playerctl previous")
          (bindWith "ALT + mouse:272" "hl.dsp.window.drag()" {mouse = true;})
          (bindWith "ALT + mouse:273" "hl.dsp.window.resize()" {mouse = true;})
        ]
        ++ bindWs
        ++ bindDirs;
    };

    # AeroSpace's service mode: f floats, esc leaves.
    submaps.service.settings.bind = [
      (bind "f" "function() hl.dispatch(hl.dsp.window.float({ action = \"toggle\" })) hl.dispatch(hl.dsp.submap(\"reset\")) end")
      (bind "escape" "hl.dsp.submap(\"reset\")")
    ];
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
    # As in KDE: screens off after an hour, no lock.
    "hypr/hypridle.conf".text = ''
      listener {
        timeout = 3600
        on-timeout = hyprctl dispatch 'hl.dsp.dpms({ action = "off" })'
        on-resume = hyprctl dispatch 'hl.dsp.dpms({ action = "on" })'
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
