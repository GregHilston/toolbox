# Minimal cross-host NixOS baseline: nix settings, networking, locale, and the
# primary user. Small enough to import even on the writerdeck (rohan), which
# deliberately skips the desktop-heavy modules/common.
{
  pkgs,
  vars,
  ...
}: {
  imports = [./upkeep.nix ./monitoring.nix];

  nix.settings = {
    experimental-features = ["nix-command" "flakes"];
    # Skip a dead substituter fast.
    connect-timeout = 5;
  };

  # Builds yield to interactive work.
  nix.daemonCPUSchedPolicy = "batch";
  systemd.services.nix-daemon.serviceConfig.OOMScoreAdjust = 250;

  boot.tmp.cleanOnBoot = true;
  networking.firewall.logRefusedConnections = false;

  # Every host on the tailnet; the operator runs the tray without sudo.
  services.tailscale = {
    enable = true;
    extraSetFlags = ["--operator=${vars.user.name}"];
  };

  # Wheel-only sudo, no lecture.
  security.sudo.execWheelOnly = true;
  security.sudo.extraConfig = "Defaults lecture = never";

  # System-level: the home-manager timer broke foundation's activation.
  programs.nh = {
    enable = true;
    clean = {
      enable = true;
      extraArgs = "--keep-since 4d --keep 5";
    };
  };

  networking.networkmanager.enable = true;

  time.timeZone = vars.system.timeZone;

  i18n = {
    defaultLocale = vars.system.locale;
    extraLocaleSettings = {
      LC_ADDRESS = vars.system.locale;
      LC_IDENTIFICATION = vars.system.locale;
      LC_MEASUREMENT = vars.system.locale;
      LC_MONETARY = vars.system.locale;
      LC_NAME = vars.system.locale;
      LC_NUMERIC = vars.system.locale;
      LC_PAPER = vars.system.locale;
      LC_TELEPHONE = vars.system.locale;
      LC_TIME = vars.system.locale;
    };
  };

  users.users.${vars.user.name} = {
    initialPassword = "password";
    isNormalUser = true;
    description = vars.user.fullName;
    extraGroups = ["networkmanager" "wheel"];
    ignoreShellProgramCheck = true;
    shell = pkgs.${vars.user.packages.shell};
    openssh.authorizedKeys.keys = vars.user.authorizedKeys;
  };
  # pkexec refuses a SHELL missing from /etc/shells.
  environment.shells = [pkgs.${vars.user.packages.shell}];
}
