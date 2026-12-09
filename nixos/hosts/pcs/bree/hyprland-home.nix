# Hyprland session: AeroSpace keys on Alt, the Noctalia shell on Super.
# Everything starts from hyprland.start, never a systemd unit, so Plasma is untouched.
# Noctalia's Lua glue follows docs.noctalia.dev → Compositor settings → Hyprland.
{
  config,
  lib,
  osConfig,
  pkgs,
  ...
}: let
  rice = osConfig.custom.riceSettings;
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

  inherit (lib.generators) mkLuaInline;
  dsp = mkLuaInline;
  bindWith = keys: dispatcher: opts: {_args = [keys (dsp dispatcher) opts];};
  bind = keys: dispatcher: bindWith keys dispatcher {};
  exec = keys: cmd: bind keys "hl.dsp.exec_cmd(${builtins.toJSON cmd})";
  noctalia = keys: cmd: exec keys "noctalia msg ${cmd}";
  media = keys: cmd:
    bindWith keys "hl.dsp.exec_cmd(\"noctalia msg ${cmd}\")" {
      locked = true;
      repeating = true;
    };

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

  noctaliaSurfaces = "^noctalia-(bar-.+|notification|dock|panel|attached-panel|osd|window-switcher)$";
in {
  # Stylix would start hyprpaper as a systemd unit that Plasma also triggers.
  stylix.targets.hyprland.hyprpaper.enable = false;

  # Base settings; the Noctalia settings app saves changes over them.
  programs.noctalia = {
    enable = true;
    settings = {
      wallpaper.default.path = "${config.stylix.image}";
      dock = {
        enabled = true;
        auto_hide = true;
        pinned = ["com.mitchellh.ghostty" "firefox" "org.kde.dolphin" "discord" "slack" "steam"];
      };
      # As in KDE: screens off after an hour, no lock, no suspend.
      idle.behavior = {
        lock.enabled = false;
        suspend.enabled = false;
        screen-off = {
          enabled = true;
          timeout = 3600;
          action = "screen_off";
        };
      };
    };
  };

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

      window_rule = {
        match.class = "dev.noctalia.Noctalia";
        float = true;
        size = "monitor_w*0.5625 monitor_h*0.85";
      };

      # Noctalia animates its own surfaces.
      layer_rule = [
        {
          name = "noctalia-no-anim";
          match.namespace = noctaliaSurfaces;
          no_anim = true;
        }
        {
          name = "noctalia-blur";
          match.namespace = noctaliaSurfaces;
          ignore_alpha = 0.5;
          blur = true;
          blur_popups = true;
        }
      ];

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
        misc.disable_hyprland_logo = true;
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
                "noctalia"
                "${pkgs.hyprpolkitagent}/libexec/hyprpolkitagent"
                # gh's token lives in the wallet.
                "kwalletd6"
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
          (resize "ALT + minus" (-50) 0)
          (resize "ALT + equal" 50 0)
          (resize "ALT + SHIFT + minus" 0 (-50))
          (resize "ALT + SHIFT + equal" 0 50)
          (bindWith "ALT + mouse:272" "hl.dsp.window.drag()" {mouse = true;})
          (bindWith "ALT + mouse:273" "hl.dsp.window.resize()" {mouse = true;})
          # Noctalia's documented binds.
          (noctalia "SUPER + space" "panel-toggle launcher")
          (noctalia "SUPER + s" "panel-toggle control-center")
          (noctalia "SUPER + comma" "settings-toggle")
          (noctalia "SUPER + c" "panel-toggle clipboard")
          (noctalia "SUPER + x" "session lock")
          (noctalia "SUPER + SHIFT + e" "panel-toggle session")
          (noctalia "Print" "screenshot-fullscreen")
          (noctalia "SHIFT + Print" "screenshot-region")
          (noctalia "SUPER + Print" "screenshot-window")
          (media "XF86AudioRaiseVolume" "volume-up")
          (media "XF86AudioLowerVolume" "volume-down")
          (media "XF86AudioMute" "volume-mute")
          (media "XF86AudioPlay" "media toggle")
          (media "XF86AudioNext" "media next")
          (media "XF86AudioPrev" "media previous")
          (exec "SUPER + Return" "ghostty")
          (bind "SUPER + SHIFT + q" "hl.dsp.window.close()")
          (bind "SUPER + SHIFT + space" "hl.dsp.window.float({ action = \"toggle\" })")
          # Caps Lock arrives as F18 (keyd).
          (exec "F18" "fluidvoice-linux --toggle")
          (exec "SHIFT + F18" "fluidvoice-linux --toggle-ai")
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
}
