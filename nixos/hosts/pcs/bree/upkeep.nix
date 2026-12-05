{
  config,
  lib,
  pkgs,
  ...
}: let
  host = config.networking.hostName;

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
in {
  programs.nh.clean = {
    dates = "Sun 03:30";
    extraArgs = lib.mkForce "--keep-since 14d --keep 5";
  };

  # Model downloads can eat 30 GB between weekly cleans.
  nix.settings = {
    min-free = 20 * 1024 * 1024 * 1024;
    max-free = 50 * 1024 * 1024 * 1024;
  };

  # No catch-up run right after a switch.
  systemd.timers.nh-clean.timerConfig.Persistent = lib.mkForce false;
  systemd.timers.docker-prune.timerConfig.Persistent = lib.mkForce false;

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
}
