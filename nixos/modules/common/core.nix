# Minimal cross-host NixOS baseline: nix settings, networking, locale, and the
# primary user. Small enough to import even on the writerdeck (rohan), which
# deliberately skips the desktop-heavy modules/common.
{
  pkgs,
  vars,
  ...
}: {
  imports = [./upkeep.nix];

  nix.settings = {
    experimental-features = ["nix-command" "flakes"];
    # llm-agents.nix builds (claude-code).
    extra-substituters = ["https://cache.numtide.com"];
    extra-trusted-public-keys = ["niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="];
  };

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
