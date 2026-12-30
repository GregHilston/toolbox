# The auto-factory's worker VM on moria. Setup: nixos/CLAUDE.md, "Factory worker VM on moria".
{
  inputs,
  lib,
  pkgs,
  vars,
  ...
}: let
  basePackages = import ../../../config/base-packages.nix pkgs;
in {
  imports = [
    ./egress.nix
    ./game.nix
    ./lima-guest.nix
    ../../../modules/common/upkeep.nix
    ../../../modules/codex.nix
  ];

  networking.hostName = "moria-worker";
  time.timeZone = vars.system.timeZone;
  i18n.defaultLocale = vars.system.locale;

  # Runs act as this user: never give it root.
  users.mutableUsers = false;
  users.users.${vars.user.name} = {
    isNormalUser = true;
    uid = 1000;
    description = vars.user.fullName;
    shell = pkgs.${vars.user.packages.shell};
    openssh.authorizedKeys.keys = lib.filter (lib.hasSuffix " bree") vars.user.authorizedKeys;
  };
  programs.zsh.enable = true;
  security.sudo.execWheelOnly = true;

  services.openssh = {
    enable = true;
    openFirewall = false;
    # A run must not add keys to its own login.
    authorizedKeysInHomedir = false;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
  };

  # No operator: ghilston must not steer the tailnet.
  services.tailscale = {
    enable = true;
    extraSetFlags = ["--accept-dns=false"];
  };

  # timesyncd never catches up after moria sleeps.
  services.chrony = {
    enable = true;
    servers = [];
    extraConfig = ''
      pool 2.nixos.pool.ntp.org iburst maxpoll 6
      makestep 1 -1
    '';
  };

  nix.settings = {
    experimental-features = ["nix-command" "flakes"];
    connect-timeout = 5;
    trusted-users = lib.mkForce ["root"];
    # llm-agents.nix builds (claude-code, codex).
    extra-substituters = ["https://cache.numtide.com"];
    extra-trusted-public-keys = ["niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="];
  };
  programs.nh = {
    enable = true;
    clean = {
      enable = true;
      extraArgs = "--keep-since 4d --keep 5";
    };
  };

  programs.nix-ld.enable = true;
  environment.systemPackages =
    basePackages.systemPackages
    # node here, not at home: pi.nix's activation looks here.
    ++ (with pkgs; [just nodejs_22 python3 stow]);
  environment.variables = {
    # Nix Python can't load wheels' libstdc++.
    UV_PYTHON_PREFERENCE = "only-managed";
    # uv's standalone Python misses NixOS's CA bundle.
    SSL_CERT_FILE = "/etc/ssl/certs/ca-certificates.crt";
  };

  home-manager.users.${vars.user.name} = {
    imports = [
      ../../../modules/home/common.nix
      ../../../modules/home/factory-worker.nix
      ../../../modules/programs/tui/git
      ../../../modules/programs/tui/pi.nix
    ];
    home.packages = with pkgs; [
      inputs.llm-agents.packages.${stdenv.hostPlatform.system}.claude-code
      uv
      dprint
      rtk
    ];
    # Without one, zsh's setup wizard greets a login.
    home.file.".zshrc".text = "";
  };

  documentation.nixos.enable = false;
  system.stateVersion = "26.05";
}
