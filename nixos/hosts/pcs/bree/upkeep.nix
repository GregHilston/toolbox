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

  virtualisation.docker.autoPrune = {
    enable = true;
    dates = "Sun 04:00";
    flags = ["--all" "--filter" "until=168h"];
  };

  # No catch-up run right after a switch.
  systemd.timers.nh-clean.timerConfig.Persistent = lib.mkForce false;
  systemd.timers.docker-prune.timerConfig.Persistent = lib.mkForce false;

  services.fwupd.enable = true;

  # Shows what each switch changed, autoUpgrade included.
  system.activationScripts.diff = {
    supportsDryActivation = true;
    text = ''
      if [[ -e /run/current-system ]]; then
        ${pkgs.nvd}/bin/nvd --nix-bin-dir=${config.nix.package}/bin diff /run/current-system "$systemConfig" || true
      fi
    '';
  };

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
