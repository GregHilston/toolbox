# Runs the factory's worker VM. Setup: nixos/CLAUDE.md, "Factory worker VM on moria".
{
  lib,
  pkgs,
  vars,
  ...
}: let
  home = "/Users/${vars.user.name}";
  log = "${home}/Library/Logs/moria-worker.log";
in {
  environment.systemPackages = [pkgs.lima];

  launchd.user.agents.moria-worker.serviceConfig = {
    # Exits 0, so stays down, until the VM exists.
    ProgramArguments = [
      "/bin/sh"
      "-c"
      "[ -d ${home}/.lima/moria-worker ] || exit 0; exec ${lib.getExe' pkgs.lima "limactl"} start --foreground moria-worker"
    ];
    EnvironmentVariables.PATH = "/usr/bin:/bin:/usr/sbin:/sbin";
    RunAtLoad = true;
    # Back after a crash, not after `limactl stop`.
    KeepAlive.SuccessfulExit = false;
    ThrottleInterval = 30;
    # Time for the guest to shut down.
    ExitTimeOut = 120;
    StandardOutPath = log;
    StandardErrorPath = log;
  };
}
