{
  config,
  lib,
  pkgs,
  ...
}: let
  krohnkite = pkgs.callPackage ./krohnkite.nix {};
  desktops = lib.range 1 9;
  perDesktop = f: lib.listToAttrs (map f desktops);
in {
  imports = [./kde-colors.nix];

  home.packages = with pkgs; [
    papirus-icon-theme
    vesktop
    fsearch
  ];

  services.easyeffects.enable = true;
  programs.vicinae.enable = true;

  stylix.targets.kde.enable = lib.mkForce false;

  # A read-only kdeglobals blocks plasma-manager's writes.
  xdg.configFile."kdeglobals".enable = lib.mkForce false;

  xdg.dataFile."kwin/scripts/krohnkite".source = krohnkite;

  programs.plasma = {
    enable = true;

    configFile.kdeglobals.KDE.AnimationDurationFactor = 0;

    powerdevil.AC.autoSuspend.action = "nothing";

    fonts.fixedWidth = {
      family = config.stylix.fonts.monospace.name;
      pointSize = config.stylix.fonts.sizes.terminal;
    };

    # Game libraries would keep Baloo busy mid-game.
    configFile.baloofilerc.General = {
      "only basic indexing" = true;
      "exclude folders" = {
        value = "$HOME/.local/share/Steam/,$HOME/.cache/,$HOME/.local/share/docker/";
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
          && busctl --user call org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell \
            evaluateScript s "$(cat ${./info-desktop.js})" \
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
      kwinrc.Plugins.krohnkiteEnabled = true;
      kwinrc."Script-krohnkite" = {
        screenGapLeft = 5;
        screenGapRight = 5;
        screenGapTop = 5;
        screenGapBottom = 5;
        screenGapBetween = 5;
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
