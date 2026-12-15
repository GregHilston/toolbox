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
  home = "/Users/${user}";
  toolbox = "${home}/${vars.paths.toolbox}";
  logs = "${home}/Library/Logs/claude-rc";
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
    launchd.user.agents.claude-rc.serviceConfig = {
      ProgramArguments = lib.splitString " " serve;
      EnvironmentVariables = env;
      RunAtLoad = true;
      KeepAlive = true;
      ThrottleInterval = 30;
      StandardOutPath = "${home}/Library/Logs/claude-rc.log";
      StandardErrorPath = "${home}/Library/Logs/claude-rc.log";
    };
    launchd.user.agents.claude-rc-watchdog.serviceConfig = {
      ProgramArguments = lib.splitString " " watchdog;
      EnvironmentVariables = env;
      StartInterval = 300;
      StandardOutPath = "${home}/Library/Logs/claude-rc-watchdog.log";
      StandardErrorPath = "${home}/Library/Logs/claude-rc-watchdog.log";
    };
  };
}
