# Setup and cutover: nixos/CLAUDE.md, "Factory hub on bree".
{
  config,
  lib,
  pkgs,
  vars,
  ...
}: let
  home = "/home/${vars.user.name}";
in {
  options.custom.factoryHub.enableTimer = lib.mkEnableOption "the supervise timer at login (the hub runs here)";

  config = {
    # Supervise must survive logout.
    users.users.${vars.user.name}.linger = true;

    systemd.user.services.auto-factory-supervise = {
      description = "auto-factory supervise";
      # The engine checkout is copied in at cutover.
      unitConfig.ConditionPathExists = "${home}/.auto-factory/engine/.venv/bin/factory";
      path = with pkgs; [dolt beads just uv git openssh bubblewrap procps coreutils];
      environment = {
        # hc lives in ~/.local/bin, outside the nix profile.
        PATH = lib.mkForce "${home}/.local/bin:/etc/profiles/per-user/${vars.user.name}/bin:${lib.makeBinPath config.systemd.user.services.auto-factory-supervise.path}:/run/current-system/sw/bin";
        AF_DOLT_HOST = vars.networking.hosts.bree.tailscale;
      };
      serviceConfig = {
        Type = "oneshot";
        WorkingDirectory = "${home}/.auto-factory/engine";
        ExecStart = "${home}/.auto-factory/engine/.venv/bin/factory supervise --once";
        # Games win over the factory's control plane.
        Nice = 10;
        StandardOutput = "append:${home}/.auto-factory/supervise.log";
        StandardError = "append:${home}/.auto-factory/supervise.log";
      };
    };

    # Off by default: a second hub would run beside moria's.
    systemd.user.timers.auto-factory-supervise = {
      description = "auto-factory supervise, every 60 s";
      wantedBy = lib.optional config.custom.factoryHub.enableTimer "timers.target";
      timerConfig = {
        OnBootSec = "1min";
        OnUnitActiveSec = "60s";
        Unit = "auto-factory-supervise.service";
      };
    };
  };
}
