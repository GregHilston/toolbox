# Keep regenerable data (models, caches, venvs, /nix) out of Time Machine.
# The list lives in bin/tm-exclude.sh; runs on change and daily.
{
  config,
  pkgs,
  ...
}: let
  home = "/Users/${config.system.primaryUser}";
  log = "/var/log/tm-exclude.log";
in {
  # `command` waits for /nix; ProgramArguments fails at boot.
  # A store copy: root never runs a user-writable script.
  launchd.daemons.tm-exclude.command = "${pkgs.bash}/bin/bash ${../../../bin/tm-exclude.sh}";
  launchd.daemons.tm-exclude.serviceConfig = {
    EnvironmentVariables.HOME = home;
    RunAtLoad = true;
    StartCalendarInterval = [
      {
        Hour = 3;
        Minute = 0;
      }
    ];
    StandardOutPath = log;
    StandardErrorPath = log;
  };
}
