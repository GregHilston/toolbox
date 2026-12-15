# Remote Control servers for the Claude app.
# Setup: nixos/docs/darwin-post-deploy.md.
{
  config,
  lib,
  pkgs,
  vars,
  ...
}: let
  cfg = config.custom.claudeRc;
  user = vars.user.name;
  home = "/home/${user}";
  toolbox = "${home}/${vars.paths.toolbox}";
  logs = "${home}/.local/state/claude-rc/logs";
  env = {
    CLAUDE_RC_LOGS = logs;
    CLAUDE_RC_PERMISSION_MODE = cfg.permissionMode;
    PATH = "${home}/.local/bin:/etc/profiles/per-user/${user}/bin:/run/current-system/sw/bin:/usr/bin:/bin:/usr/sbin:/sbin";
  };
  serve = "${pkgs.bash}/bin/bash ${toolbox}/bin/claude-rc-all.sh";
  watchdog = "${pkgs.python3}/bin/python3 ${toolbox}/bin/claude-rc-watchdog.py";
in {
  options.custom.claudeRc.permissionMode = lib.mkOption {
    type = lib.types.str;
    description = "Permission mode of the sessions the app spawns.";
  };

  config = {
    users.users.${user}.linger = true;

    systemd.user.services.claude-rc = {
      description = "Claude Remote Control servers";
      wantedBy = ["default.target"];
      environment = lib.mapAttrs (_: lib.mkForce) env;
      unitConfig.StartLimitIntervalSec = 0;
      serviceConfig = {
        ExecStart = serve;
        Restart = "always";
        RestartSec = 30;
      };
    };
    systemd.user.services.claude-rc-watchdog = {
      description = "Heal Claude Remote Control servers";
      environment = lib.mapAttrs (_: lib.mkForce) env;
      serviceConfig = {
        Type = "oneshot";
        ExecStart = watchdog;
      };
    };
    systemd.user.timers.claude-rc-watchdog = {
      wantedBy = ["timers.target"];
      timerConfig = {
        OnBootSec = "5min";
        OnUnitActiveSec = "5min";
      };
    };
  };
}
