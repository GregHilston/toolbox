{
  config,
  inputs,
  lib,
  osConfig,
  pkgs,
  ...
}: let
  rice = osConfig.custom.riceSettings;
  krohnkite = pkgs.callPackage ./krohnkite.nix {};
  desktops = lib.range 1 9;
  perDesktop = f: lib.listToAttrs (map f desktops);
  colors = config.lib.stylix.colors;
  rgb = n: "${colors."${n}-rgb-r"},${colors."${n}-rgb-g"},${colors."${n}-rgb-b"}";
  # Base16 to ANSI: 1-6 are red..cyan, 7 the foreground.
  ansi = [["base00" "base03"] ["base08" "base08"] ["base0B" "base0B"] ["base0A" "base0A"] ["base0D" "base0D"] ["base0E" "base0E"] ["base0C" "base0C"] ["base05" "base07"]];
  konsoleScheme =
    {
      Background.Color = rgb "base00";
      Foreground.Color = rgb "base05";
    }
    // lib.listToAttrs (lib.imap0 (i: p: lib.nameValuePair "Color${toString i}" {Color = rgb (lib.elemAt p 0);}) ansi)
    // lib.listToAttrs (lib.imap0 (i: p: lib.nameValuePair "Color${toString i}Intense" {Color = rgb (lib.elemAt p 1);}) ansi);
  tb = rice.titlebar;
  kw = file: group: key: value: "kwriteconfig6 --file ${file} --group ${group} --key ${key} '${value}'";
  # Desktop widgets are Greg's; Plasma repacks scripted ones.
  layout = pkgs.writeText "desktop-layout.js" ''
    for (const old of panels()) old.remove();
    let p, t;
    ${rice.panels}
  '';
in {
  imports = [./look.nix ./kde-colors.nix ./hyprland-home.nix ./key-menu.nix ./hyprland-training-wheels.nix ../../../modules/home/paperless-inbox.nix];

  custom.paperlessInbox.enable = true;

  programs.direnv-instant.enable = true;

  # Default pastes the selection, not clipboard.
  programs.ghostty.settings.keybind = [
    "shift+insert=paste_from_clipboard"
    # Super+Backspace's Shift+Home: kill line, not scroll.
    "shift+home=text:\\x15"
  ];

  # Reads the 1Password-rendered config; absent until `just secrets`.
  systemd.user.services.wayvnc = {
    Unit = {
      Description = "wayvnc VNC server";
      After = ["graphical-session.target"];
      PartOf = ["graphical-session.target"];
      ConditionPathExists = "%h/Git/toolbox/nixos/secrets/wayvnc.conf";
    };
    Service = {
      # wayvnc exits when its -o monitor is missing.
      ExecStart = pkgs.writeShellScript "wayvnc-start" ''
        ${pkgs.gnugrep}/bin/grep -qs . /sys/class/drm/card*-DP-1/modes && set -- -o DP-1
        exec ${lib.getExe pkgs.wayvnc} -C ~/Git/toolbox/nixos/secrets/wayvnc.conf "$@"
      '';
      Restart = "on-failure";
      RestartSec = 10;
    };
    Install.WantedBy = ["graphical-session.target"];
  };

  # F18 is FluidVoice's here.
  services.handy.enable = false;
  services.fluidvoice-linux.enable = true;

  # llama-server owns the VRAM.
  services.handy.accelerator = "cpu";

  home.packages = with pkgs; [
    (
      if rice.folders == null
      then papirus-icon-theme
      else papirus-icon-theme.override {color = rice.folders;}
    )
    bibata-cursors
    inter
    fsearch
    protontricks
    protonup-qt
    telegram-desktop
    nautilus
    sushi
    kdePackages.filelight # sunburst disk-usage map
    wl-clipboard
    pwvucontrol
    ripdrag
    hyprpicker
    # Moria's casks and HM packages.
    anki
    blender
    calibre
    moonlight-qt
    glances
    lazydocker
    restic
    whisper-ctranslate2
    # Moria's brews.
    awscli2
    git-filter-repo
    ghostscript
    hcloud
    imagemagick
    typst
    libreoffice
    proton-vpn
  ];

  # SSH keys live in 1Password, which prompts.
  # programs.gh would own gh's own config.yml.
  programs.git.settings = {
    url."https://github.com/".insteadOf = ["git@github.com:" "ssh://git@github.com/"];
    credential."https://github.com".helper = ["" "!${lib.getExe pkgs.gh} auth git-credential"];
  };

  programs.thunderbird = {
    enable = true;
    profiles = {};
  };

  # Owning mimeapps.list drops app-set defaults: list them.
  xdg.mimeApps = {
    enable = true;
    defaultApplications =
      lib.genAttrs [
        "x-scheme-handler/http"
        "x-scheme-handler/https"
        "x-scheme-handler/chrome"
        "text/html"
        "application/xhtml+xml"
        "application/x-extension-htm"
        "application/x-extension-html"
        "application/x-extension-shtml"
        "application/x-extension-xhtml"
        "application/x-extension-xht"
      ] (_: "firefox.desktop")
      // {
        "inode/directory" = "org.gnome.Nautilus.desktop";
        "x-scheme-handler/claude" = "claude.desktop";
        "x-scheme-handler/claude-cli" = "claude-code-url-handler.desktop";
        "x-scheme-handler/slack" = "slack.desktop";
        "x-scheme-handler/discord" = "vesktop.desktop";
      };
  };

  # Every ~/Git clone on bree is Greg's.
  programs.direnv.config.whitelist.prefix = ["${config.home.homeDirectory}/Git"];

  programs.vicinae.enable = true;

  # The RTX 3080 decodes AV1 in hardware.
  programs.firefox.profiles.default.settings."media.av1.enabled" = lib.mkForce true;

  # Steam games load it via MANGOHUD in bree/default.nix.
  programs.mangohud = {
    enable = true;
    settings = {
      toggle_hud = "Shift_R+F12";
      fps = true;
      fps_metrics = "avg,0.01";
      frame_timing = true;
      frametime = true;
      cpu_stats = true;
      cpu_temp = true;
      gpu_stats = true;
      gpu_temp = true;
    };
  };

  stylix.targets.kde.enable = lib.mkForce false;

  xdg.dataFile."kwin/scripts/krohnkite".source = krohnkite;

  # Stylix's own Kvantum templates; its qt target would break Plasma's platform theme.
  xdg.configFile = {
    # A read-only kdeglobals blocks plasma-manager's writes.
    "kdeglobals".enable = lib.mkForce false;
    "Kvantum/kvantum.kvconfig".text = lib.generators.toINI {} {General.theme = "Base16Kvantum";};
    "Kvantum/Base16Kvantum/Base16Kvantum.kvconfig".source = colors {
      template = "${inputs.stylix}/modules/qt/kvconfig.mustache";
      extension = ".kvconfig";
    };
    "Kvantum/Base16Kvantum/Base16Kvantum.svg".source = colors {
      template = "${inputs.stylix}/modules/qt/kvantum.svg.mustache";
      extension = ".svg";
    };

    # LazyVim loads this colorscheme in place of tokyonight.
    "nvim/lua/plugins/rice.lua".text = ''
      return {
        { "RRethy/base16-nvim" },
        {
          "LazyVim/LazyVim",
          opts = {
            colorscheme = function()
              require("base16-colorscheme").setup({
                ${lib.concatMapStringsSep ", " (n: "${n} = '#${colors.${n}}'") ["base00" "base01" "base02" "base03" "base04" "base05" "base06" "base07" "base08" "base09" "base0A" "base0B" "base0C" "base0D" "base0E" "base0F"]}
              })
            end,
          },
        },
      }
    '';
  };

  # .p10k.zsh sources this when present; Macs have no such file.
  home.file.".p10k-rice.zsh".text = ''
    typeset -g POWERLEVEL9K_OS_ICON_FOREGROUND='#${colors.base05}'
    typeset -g POWERLEVEL9K_DIR_FOREGROUND='#${colors.base0D}'
    typeset -g POWERLEVEL9K_DIR_SHORTENED_FOREGROUND='#${colors.base04}'
    typeset -g POWERLEVEL9K_DIR_ANCHOR_FOREGROUND='#${colors.base0C}'
    typeset -g POWERLEVEL9K_PROMPT_CHAR_OK_{VIINS,VICMD,VIVIS,VIOWR}_FOREGROUND='#${colors.base0B}'
    typeset -g POWERLEVEL9K_PROMPT_CHAR_ERROR_{VIINS,VICMD,VIVIS,VIOWR}_FOREGROUND='#${colors.base08}'
    typeset -g POWERLEVEL9K_VCS_CLEAN_FOREGROUND='#${colors.base0B}'
    typeset -g POWERLEVEL9K_VCS_UNTRACKED_FOREGROUND='#${colors.base0B}'
    typeset -g POWERLEVEL9K_VCS_MODIFIED_FOREGROUND='#${colors.base0A}'
    typeset -g POWERLEVEL9K_STATUS_OK_FOREGROUND='#${colors.base0B}'
    typeset -g POWERLEVEL9K_STATUS_ERROR_FOREGROUND='#${colors.base08}'
    typeset -g POWERLEVEL9K_COMMAND_EXECUTION_TIME_FOREGROUND='#${colors.base04}'
    typeset -g POWERLEVEL9K_NIX_SHELL_FOREGROUND='#${colors.base0C}'
    typeset -g POWERLEVEL9K_DIRENV_FOREGROUND='#${colors.base0A}'
  '';

  programs.konsole = {
    enable = true;
    defaultProfile = "Rice";
    profiles.Rice = {
      colorScheme = "Rice";
      font = {
        name = config.stylix.fonts.monospace.name;
        size = config.stylix.fonts.sizes.terminal;
      };
    };
    customColorSchemes.Rice = konsoleScheme;
  };

  programs.plasma = {
    enable = true;

    configFile.kdeglobals.KDE.AnimationDurationFactor = rice.animation;

    fonts.general = {
      family = rice.font;
      pointSize = 10;
    };

    powerdevil.AC = {
      autoSuspend.action = "nothing";
      dimDisplay.idleTimeout = 30 * 60;
      turnOffDisplay.idleTimeout = 60 * 60;
    };

    input.keyboard = {
      repeatDelay = 250;
      repeatRate = 40.0;
    };

    fonts.fixedWidth = {
      family = config.stylix.fonts.monospace.name;
      pointSize = config.stylix.fonts.sizes.terminal;
    };

    # Game libraries would keep Baloo busy mid-game.
    configFile.baloofilerc.General = {
      "only basic indexing" = true;
      "exclude folders" = {
        value = "$HOME/.local/share/Steam/,$HOME/.cache/";
        shellExpand = true;
      };
    };

    # Starts before KWin; a relogin gets wayland-1.
    startup.startupScript.theme.text = ''
      ok=0
      for _ in $(seq 20); do
        sleep 3
        export "$(systemctl --user show-environment | grep '^WAYLAND_DISPLAY=' || echo WAYLAND_DISPLAY=)"
        [ -S "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY" ] || continue
        plasma-apply-lookandfeel -a ${rice.laf} \
          && plasma-apply-colorscheme ${config.custom.kdeColorScheme} \
          && ${pkgs.kdePackages.plasma-workspace}/libexec/plasma-changeicons ${rice.icons} \
          && plasma-apply-wallpaperimage ${config.stylix.image} \
          && plasma-apply-cursortheme ${rice.cursor} \
          && ${kw "kdeglobals" "KDE" "widgetStyle" (
        if rice.kvantum
        then "kvantum"
        else "breeze"
      )} \
          && ${kw "kwinrc" "org.kde.kdecoration2" "ButtonsOnLeft" tb.left} \
          && ${kw "kwinrc" "org.kde.kdecoration2" "ButtonsOnRight" tb.right} \
          && ${kw "kwinrc" "org.kde.kdecoration2" "BorderSize" tb.border} \
          && ${kw "kwinrc" "org.kde.kdecoration2" "BorderSizeAuto" "false"} \
          && busctl --user call org.kde.KWin /KWin org.kde.KWin reconfigure \
          && busctl --user call org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell \
            evaluateScript s "$(cat ${layout})" \
          && systemctl --user restart plasma-plasmashell \
          && { ok=1; break; }
      done
      [ $ok -eq 1 ]
    '';

    kwin.virtualDesktops = {
      number = 9;
      rows = 1;
    };

    kscreenlocker = {
      autoLock = false;
      lockOnResume = false;
    };

    configFile = {
      kwinrc.Plugins = {
        krohnkiteEnabled = true;
        blurEnabled = rice.blur;
      };
      kwinrc."Script-krohnkite" = {
        screenGapLeft = rice.gap;
        screenGapRight = rice.gap;
        screenGapTop = rice.gap;
        screenGapBottom = rice.gap;
        screenGapBetween = rice.gap;
        inherit (rice) noTileBorder;
      };
    };

    shortcuts = {
      "services/org.kde.krunner.desktop"._launch = "Alt+Space";
      # Plasma's defaults steal Meta+L and Meta+1..9.
      ksmserver."Lock Session" = "Screensaver";
      plasmashell = perDesktop (n: lib.nameValuePair "activate task manager entry ${toString n}" "none");
      kwin =
        {
          "Window Fullscreen" = "Meta+F";
          KrohnkiteToggleFloat = "Meta+Shift+F";
          KrohnkiteFloatAll = "none";
          KrohnkiteFocusLeft = "Meta+H";
          KrohnkiteFocusDown = "Meta+J";
          KrohnkiteFocusUp = "Meta+K";
          KrohnkiteFocusRight = "Meta+L";
          KrohnkiteShiftLeft = "Meta+Shift+H";
          KrohnkiteShiftDown = "Meta+Shift+J";
          KrohnkiteShiftUp = "Meta+Shift+K";
          KrohnkiteShiftRight = "Meta+Shift+L";
        }
        // perDesktop (n: lib.nameValuePair "Switch to Desktop ${toString n}" "Meta+${toString n}")
        // perDesktop (n: lib.nameValuePair "Window to Desktop ${toString n}" "Meta+Shift+${toString n}");
    };

    # Shift+Caps Lock arrives as Shift+F18.
    shortcuts."com.altic.fluidvoice.linux" = {
      dictate = "F18";
      dictate-ai = "Shift+F18";
    };

    hotkeys.commands.vicinae = {
      name = "Vicinae";
      key = "Meta+Shift+Space";
      command = "vicinae toggle";
    };
  };
}
