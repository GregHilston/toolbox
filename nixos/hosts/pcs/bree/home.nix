{
  config,
  lib,
  osConfig,
  pkgs,
  ...
}: let
  rice = osConfig.custom.riceSettings;
  krohnkite = pkgs.callPackage ./krohnkite.nix {};
  desktops = lib.range 1 9;
  perDesktop = f: lib.listToAttrs (map f desktops);
  layout = pkgs.writeText "desktop-layout.js" ''
    for (const old of panels()) old.remove();
    let p, t;
    ${rice.panels}
    ${builtins.readFile ./info-desktop.js}
  '';
in {
  imports = [./kde-colors.nix];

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
  ];

  # Every ~/Git clone on bree is Greg's.
  programs.direnv.config.whitelist.prefix = ["${config.home.homeDirectory}/Git"];

  services.easyeffects.enable = true;
  programs.vicinae.enable = true;

  # The RTX 3080 decodes AV1 in hardware.
  programs.firefox.profiles.default.settings."media.av1.enabled" = lib.mkForce true;

  # Per game in Steam: mangohud %command%.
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

  # A read-only kdeglobals blocks plasma-manager's writes.
  xdg.configFile."kdeglobals".enable = lib.mkForce false;

  xdg.dataFile."kwin/scripts/krohnkite".source = krohnkite;

  programs.plasma = {
    enable = true;

    configFile.kdeglobals.KDE.AnimationDurationFactor = rice.animation;

    fonts.general = {
      family = rice.font;
      pointSize = 10;
    };

    powerdevil.AC.autoSuspend.action = "nothing";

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

    # Runs before KWin accepts clients; retry, don't crash.
    startup.startupScript.theme.text = ''
      for _ in 1 2 3 4 5 6 7 8 9 10; do
        sleep 3
        plasma-apply-lookandfeel -a org.kde.breezedark.desktop \
          && plasma-apply-colorscheme ${config.custom.kdeColorScheme} \
          && ${pkgs.kdePackages.plasma-workspace}/libexec/plasma-changeicons Papirus-Dark \
          && plasma-apply-wallpaperimage ${config.stylix.image} \
          && plasma-apply-cursortheme ${rice.cursor} \
          && busctl --user call org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell \
            evaluateScript s "$(cat ${layout})" \
          && systemctl --user restart plasma-plasmashell \
          && exit 0
      done
      exit 1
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

    hotkeys.commands.vicinae = {
      name = "Vicinae";
      key = "Meta+Shift+Space";
      command = "vicinae toggle";
    };
  };
}
