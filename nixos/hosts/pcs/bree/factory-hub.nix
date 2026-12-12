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
  options.custom.factoryHub.enableTimer = lib.mkEnableOption "the supervise timer at boot (bree is the hub)";

  config = {
    # Supervise must survive logout.
    users.users.${vars.user.name}.linger = true;

    systemd.user.services.auto-factory-supervise = {
      description = "auto-factory supervise";
      # The engine checkout is copied in at cutover.
      unitConfig.ConditionPathExists = "${home}/.auto-factory/engine/.venv/bin/factory";
      path = with pkgs; [dolt beads just uv git openssh bubblewrap procps coreutils socat];
      environment = {
        # hc is hand-installed, outside nix.
        PATH = lib.mkForce "${home}/.local/bin:/etc/profiles/per-user/${vars.user.name}/bin:${lib.makeBinPath config.systemd.user.services.auto-factory-supervise.path}:/run/current-system/sw/bin";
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

    # Enabled, it runs a second hub.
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
