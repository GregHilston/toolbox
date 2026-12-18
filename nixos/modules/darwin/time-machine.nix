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
  launchd.daemons.tm-exclude.serviceConfig = {
    # A store copy: root never runs a user-writable script.
    ProgramArguments = ["${pkgs.bash}/bin/bash" "${../../../bin/tm-exclude.sh}"];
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
