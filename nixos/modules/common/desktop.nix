# Desktop host switch: PipeWire, the 1Password GUI, KDE Connect and (through ../home/default.nix)
# the GUI home packages. Plasma 6 and the Chromium nix-ld libraries are sub-switches
# that follow it, so a host can have a desktop without KDE (mines' i3 specialisation).
#
# This option is the single switch for "is this a desktop host": the GUI home
# packages in ../home/default.nix read it back through osConfig. A GUI host sets
# it in its own config (isengard, bree); everything else defaults to off.
{
  config,
  lib,
  options,
  pkgs,
  vars,
  ...
}: let
  cfg = config.custom.desktop;
in {
  options.custom.desktop = {
    enable = lib.mkEnableOption "a desktop host (PipeWire, 1Password GUI, GUI home packages)";
    plasma.enable = lib.mkOption {
      type = lib.types.bool;
      default = cfg.enable;
      description = "The KDE Plasma stack (X server, SDDM, Plasma 6).";
    };
    chromiumLibs.enable = lib.mkOption {
      type = lib.types.bool;
      default = cfg.enable;
      description = "nix-ld libraries for Playwright's downloaded Chromium.";
    };
  };

  config = lib.mkMerge [
    (lib.mkIf cfg.plasma.enable {
      services = {
        xserver.enable = true;
        displayManager.sddm.enable = true;
        desktopManager.plasma6.enable = true;

        xserver.xkb = {
          layout = "us";
          variant = "";
        };
      };
    })

    (lib.mkIf cfg.enable {
      services.pipewire = {
        enable = true;
        alsa.enable = true;
        alsa.support32Bit = true;
        pulse.enable = true;
      };

      security.rtkit.enable = true;

      programs.localsend.enable = true;
      programs.kdeconnect.enable = true;

      # 1Password GUI (desktop app + polkit integration). The CLI
      # (programs._1password) stays in modules/common for headless hosts.
      programs._1password-gui = {
        enable = true;
        polkitPolicyOwners = [vars.user.name];
      };
    })

    (lib.mkIf cfg.chromiumLibs.enable {
      programs.nix-ld.libraries =
        options.programs.nix-ld.libraries.default
        ++ (with pkgs; [
          glib
          nss
          nspr
          atk
          at-spi2-atk
          at-spi2-core
          dbus
          expat
          libx11
          libxcomposite
          libxdamage
          libxext
          libxfixes
          libxrandr
          libxcb
          libxkbcommon
          libgbm
          libdrm
          alsa-lib
          cups
          pango
          cairo
          gtk3
        ]);
    })
  ];
}
