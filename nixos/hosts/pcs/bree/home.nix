{
  lib,
  pkgs,
  ...
}: let
  krohnkite = pkgs.callPackage ./krohnkite.nix {};
  desktops = lib.range 1 9;
  perDesktop = f: lib.listToAttrs (map f desktops);
in {
  home.packages = with pkgs; [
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

    workspace.lookAndFeel = "org.kde.breezedark.desktop";

    # plasma-manager can't declare monitors (its issue #172).
    startup.startupScript.monitors.text = ''
      kscreen-doctor \
        output.DP-3.mode.1920x1080@144 output.DP-3.rotation.left output.DP-3.position.0,0 \
        output.DP-1.mode.2560x1440@144 output.DP-1.position.1080,0 output.DP-1.primary \
        output.DP-2.mode.1920x1080@144 output.DP-2.rotation.right output.DP-2.position.3640,0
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
