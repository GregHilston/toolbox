{
  config,
  lib,
  pkgs,
  vars,
  ...
}: let
  host = config.networking.hostName;

  agent-docker-gc = pkgs.writeShellApplication {
    name = "agent-docker-gc";
    runtimeInputs = with pkgs; [docker coreutils findutils];
    text = builtins.readFile ./agent-docker-gc.sh;
  };

  check-update = pkgs.writeShellApplication {
    name = "check-update";
    runtimeInputs = with pkgs; [nvd libnotify gnugrep coreutils];
    text = ''
      staged=/nix/var/nix/profiles/system
      [ "$(readlink -f "$staged")" = "$(readlink -f /run/current-system)" ] && exit 0
      summary=$(nvd diff /run/current-system "$staged" | grep -E '^\[|Closure size' | tail -n 15)
      notify-send --app-name=NixOS --icon=system-software-update \
        "${host}: update staged, reboot to apply" \
        "$summary"
    '';
  };

  notify-gc-failed = pkgs.writeShellScript "agent-docker-gc-failed" ''
    export XDG_RUNTIME_DIR=/run/user/$(id -u)
    export DBUS_SESSION_BUS_ADDRESS=unix:path=$XDG_RUNTIME_DIR/bus
    ${pkgs.libnotify}/bin/notify-send --app-name=docker --urgency=critical \
      "${host}: agent stack cleanup failed" \
      "journalctl -u agent-docker-gc"
  '';
in {
  imports = [../../../modules/common/notify-failure.nix];

  # A weekly clean let lock bumps fill /.
  programs.nh.clean = {
    dates = "03:00";
    extraArgs = lib.mkForce "--keep 3";
  };

  # A build can outgrow what the clean frees.
  nix.settings = {
    min-free = 20 * 1024 * 1024 * 1024;
    max-free = 50 * 1024 * 1024 * 1024;
  };

  # Unattended: a failure is otherwise invisible.
  systemd.services.nixos-upgrade.unitConfig.OnFailure = "notify-failure@%n.service";
  systemd.services.nh-clean.unitConfig.OnFailure = "notify-failure@%n.service";
  systemd.services.docker-prune.unitConfig.OnFailure = "notify-failure@%n.service";

  # No catch-up run right after a switch.
  systemd.timers.nh-clean.timerConfig.Persistent = lib.mkForce false;
  systemd.timers.docker-prune.timerConfig.Persistent = lib.mkForce false;

  # Agents name test stacks agent-<task>; nothing else is touched.
  systemd.services.agent-docker-gc = {
    description = "Remove stopped agent-* compose stacks";
    after = ["docker.service"];
    requires = ["docker.service"];
    unitConfig.OnFailure = "agent-docker-gc-failed.service";
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${agent-docker-gc}/bin/agent-docker-gc";
    };
  };
  systemd.services.agent-docker-gc-failed.serviceConfig = {
    Type = "oneshot";
    User = vars.user.name;
    ExecStart = notify-gc-failed;
  };
  systemd.timers.agent-docker-gc = {
    wantedBy = ["timers.target"];
    timerConfig = {
      OnCalendar = "daily";
      Persistent = false;
    };
  };

  services.fwupd.enable = true;

  environment.systemPackages = [check-update];

  # Reads what autoUpgrade staged; builds nothing.
  systemd.user.services.check-update = {
    description = "Notify when autoUpgrade staged a new ${host} system";
    serviceConfig.Type = "oneshot";
    script = "${check-update}/bin/check-update";
  };
  systemd.user.timers.check-update = {
    wantedBy = ["timers.target"];
    timerConfig = {
      OnCalendar = "*-*-* 09:00";
      Persistent = false;
    };
  };

  # A full / has stalled builds and upgrades here.
  systemd.user.services.disk-warn = {
    description = "Warn when / passes 90% used";
    path = [pkgs.libnotify pkgs.coreutils pkgs.gawk];
    serviceConfig.Type = "oneshot";
    script = ''
      used=$(df --output=pcent / | awk 'NR==2 {print $1+0}')
      [ "$used" -lt 90 ] || notify-send --app-name=disk --urgency=critical \
        "${host}: / is $used% full" "nh clean all --keep 3; docker system prune"
    '';
  };
  systemd.user.timers.disk-warn = {
    wantedBy = ["timers.target"];
    timerConfig.OnCalendar = "hourly";
  };
}
