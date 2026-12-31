# Hyprland session: AeroSpace keys on Alt, the Noctalia shell on Super.
# Everything starts from hyprland.start, never a systemd unit, so Plasma is untouched.
# Noctalia's Lua glue follows docs.noctalia.dev → Compositor settings → Hyprland.
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}: let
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

  # splitratio acts on the focused window's parent.
  equalize = ''
    function()
      local orig = hl.get_active_window()
      for _, w in ipairs(hl.get_workspace_windows(hl.get_active_workspace())) do
        if not w.floating then
          hl.dispatch(hl.dsp.focus({ window = w }))
          hl.dispatch(hl.dsp.layout("splitratio 1 exact"))
        end
      end
      if orig then hl.dispatch(hl.dsp.focus({ window = orig })) end
    end'';

  # A class of its own keeps it apart from the single-instance Ghostty.
  dropdownClass = "com.mitchellh.ghostty.dropdown";

  # Nebula: wallhaven.cc/w/mdppmk. Galaxy Waves: fetched, unlicensed.
  wallpapers = {
    "deep-blue-nebula.jpg" = ./wallpapers/deep-blue-nebula.jpg;
    "galaxy-waves.jpg" = pkgs.fetchurl {
      url = "https://raw.githubusercontent.com/orangci/walls-catppuccin-mocha/master/galaxy-waves.jpg";
      hash = "sha256-gLwo8f21SNNPDenrxliYCDP2kltLRf78pQLX5LadHH0=";
    };
  };

  # Noctalia saves the path; store paths get collected.
  wallpaperDir = "${config.home.homeDirectory}/Pictures/wallpapers";

  noctaliaSurfaces = "^noctalia-(bar-.+|notification|dock|panel|attached-panel|osd|window-switcher)$";
in {
  # Noctalia's hyprland template owns the border colors.
  stylix.targets.hyprland.enable = false;

  # Base settings; the Noctalia settings app saves changes over them.
  programs.noctalia = {
    enable = true;
    settings = {
      # The picker (Super+,) lists the folder; span flows one image across all three.
      wallpaper = {
        default.path = "${wallpaperDir}/deep-blue-nebula.jpg";
        # Writable: the Wallhaven browser saves here.
        directory = wallpaperDir;
        fill_mode = "span";
      };
      plugins = {
        enabled = ["noctalia/wallhaven"];
        source = [
          {
            name = "official";
            kind = "path";
            location = "${inputs.noctalia-plugins}";
            enabled = true;
          }
        ];
      };
      brightness.enable_ddcutil = true;
      location.auto_locate = true;
      weather.unit = "imperial";
      # Hide, never quit: dictation needs it.
      widget.tray.hidden = ["fluidvoice"];
      widget.clock = {
        format = "{:%a %b %-d  %-I:%M %p}";
        tooltip_format = "{:%A, %B %-d, %Y}";
      };
      widget.weather.show_condition = false;
      # UPower drops it while the headset is off.
      widget.headset = {
        type = "battery";
        device = "Arctis 9";
      };
      bar.default.center = ["clock" "weather"];
      bar.default.end = ["cpu" "ram" "media" "tray" "network" "bluetooth" "privacy" "input_volume" "volume" "headset" "brightness" "nightlight" "caffeine" "clipboard" "control-center" "notifications" "session"];
      nightlight = {
        enabled = true;
        temperature_night = 4000;
      };
      dock = {
        enabled = true;
        auto_hide = true;
        pinned = ["com.mitchellh.ghostty" "firefox" "org.kde.dolphin" "discord" "slack" "md.obsidian.Obsidian" "code" "steam"];
      };
      # As on moria: screens off after 30 min. No lock: Sunshine can't stream one.
      shell.screenshot.directory = "${config.home.homeDirectory}/Pictures/screenshots";
      idle.behavior = {
        lock.enabled = false;
        suspend.enabled = false;
        screen-off = {
          enabled = true;
          timeout = 1800;
          action = "screen_off";
        };
      };
    };
  };

  home.file =
    {"Pictures/screenshots/.keep".text = "";}
    // lib.mapAttrs' (name: source: lib.nameValuePair "${wallpaperDir}/${name}" {inherit source;}) wallpapers;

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

      window_rule = [
        {
          match.class = "dev.noctalia.Noctalia";
          float = true;
          size = "monitor_w*0.5625 monitor_h*0.85";
        }
        {
          match.class = "^${lib.escapeRegex dropdownClass}$";
          float = true;
          size = "monitor_w*0.7 monitor_h*0.6";
          center = true;
        }
        # Tears only while fullscreen and alone on the monitor.
        {
          name = "tear-games";
          match.class = "^(steam_app_.*|gamescope)$";
          immediate = true;
        }
      ];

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
        {_args = ["XCURSOR_SIZE" (toString config.stylix.cursor.size)];}
        {_args = ["XCURSOR_THEME" config.stylix.cursor.name];}
        {_args = ["QT_QPA_PLATFORMTHEME" "qt6ct"];}
        {_args = ["__GLX_VENDOR_LIBRARY_NAME" "nvidia"];}
      ];

      config = {
        general = {
          gaps_in = 5;
          gaps_out = 12;
          border_size = 2;
          layout = "dwindle";
          allow_tearing = true;
        };
        decoration = {
          rounding = 10;
          blur = {
            enabled = true;
            size = 5;
            passes = 2;
          };
          shadow = {
            enabled = true;
            range = 16;
            render_power = 3;
          };
        };
        animations.enabled = true;
        dwindle.preserve_split = true;
        input = {
          kb_layout = "us";
          follow_mouse = 1;
          repeat_delay = 250;
          repeat_rate = 40;
        };
        misc = {
          disable_hyprland_logo = true;
          # 3 = adaptive sync for fullscreen games only.
          vrr = 3;
        };
      };

      curve = [
        {
          _args = [
            "easeOutQuint"
            {
              type = "bezier";
              points = [[0.23 1] [0.32 1]];
            }
          ];
        }
      ];
      animation = [
        {
          leaf = "windows";
          enabled = true;
          speed = 4;
          bezier = "easeOutQuint";
          style = "popin 88%";
        }
        {
          leaf = "fade";
          enabled = true;
          speed = 3;
          bezier = "easeOutQuint";
        }
        {
          leaf = "workspaces";
          enabled = true;
          speed = 4;
          bezier = "easeOutQuint";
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
                # Its SSH agent and op CLI need the app.
                "1password --silent"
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
          # Dwindle zeroes the axis a window fills.
          (resize "ALT + minus" (-50) (-50))
          (resize "ALT + equal" 50 50)
          (bind "ALT + SHIFT + equal" equalize)
          (bindWith "ALT + mouse:272" "hl.dsp.window.drag()" {mouse = true;})
          (bindWith "ALT + mouse:273" "hl.dsp.window.resize()" {mouse = true;})
          # Cmd owns Super+letter (mac-keys.nix).
          (noctalia "SUPER + space" "panel-toggle launcher")
          (exec "ALT + space" "wlr-which-key")
          (noctalia "SUPER + CTRL + s" "panel-toggle control-center")
          (noctalia "SUPER + comma" "settings-toggle")
          (noctalia "SUPER + CTRL + v" "panel-toggle clipboard")
          (noctalia "SUPER + CTRL + q" "session lock")
          (noctalia "SUPER + SHIFT + e" "panel-toggle session")
          (noctalia "SUPER + Tab" "window-switcher")
          (exec "SUPER + CTRL + p" "hyprpicker -a")
          (noctalia "SUPER + CTRL + w" "panel-toggle noctalia/wallhaven:browser")
          (noctalia "Print" "screenshot-fullscreen")
          (noctalia "SHIFT + Print" "screenshot-region")
          (noctalia "SUPER + Print" "screenshot-window")
          (noctalia "ALT + Print" "screenshot-annotate")
          # macOS: 3 screen, 4 region, 5 region then edit.
          (noctalia "SUPER + SHIFT + 3" "screenshot-fullscreen")
          (noctalia "SUPER + CTRL + SHIFT + 3" "screenshot-fullscreen all")
          (noctalia "SUPER + SHIFT + 4" "screenshot-region")
          (noctalia "SUPER + SHIFT + 5" "screenshot-region --annotate")
          (media "XF86AudioRaiseVolume" "volume-up")
          (media "XF86AudioLowerVolume" "volume-down")
          (media "XF86AudioMute" "volume-mute")
          (media "XF86AudioPlay" "media toggle")
          (media "XF86AudioNext" "media next")
          (media "XF86AudioPrev" "media previous")
          (exec "SUPER + Return" "ghostty")
          # Windows: Win+E, Task Manager. macOS: Force Quit.
          (exec "SUPER + e" "nautilus")
          (exec "CTRL + SHIFT + Escape" "ghostty -e btop")
          (exec "SUPER + ALT + Escape" "hyprctl kill")
          (bind "SUPER + grave" "hl.dsp.workspace.toggle_special(\"term\")")
          # Minimize stand-in, as Alt+n / Alt+Shift+n.
          (bind "SUPER + m" "hl.dsp.workspace.toggle_special(\"minimized\")")
          (bind "SUPER + SHIFT + m" "hl.dsp.window.move({ workspace = \"special:minimized\", follow = false })")
          (bind "SUPER + SHIFT + q" "hl.dsp.window.close()")
          (bind "SUPER + SHIFT + space" "hl.dsp.window.float({ action = \"toggle\" })")
          # keyd's Caps Lock F18 is XF86Launch9 in xkb.
          (exec "XF86Launch9" "fluidvoice-linux --toggle")
          (exec "SHIFT + XF86Launch9" "fluidvoice-linux --toggle-ai")
        ]
        ++ bindWs
        ++ bindDirs;
    };

    # Noctalia writes this file once a template renders.
    extraConfig = ''
      pcall(function() require("noctalia").apply_theme() end)

      -- Starts on first toggle; the session survives hiding.
      hl.on("workspace.created", function(ws)
        if ws.name == "special:term" and ws.is_empty then
          hl.exec_cmd("ghostty --class=${dropdownClass}")
        end
      end)
    '';

    # AeroSpace's service mode: f floats, esc leaves.
    submaps.service.settings.bind = [
      (bind "f" "function() hl.dispatch(hl.dsp.window.float({ action = \"toggle\" })) hl.dispatch(hl.dsp.submap(\"reset\")) end")
      (bind "escape" "hl.dsp.submap(\"reset\")")
    ];
  };
}
