{
  config,
  lib,
  pkgs,
  ...
}: let
  flake = lib.head (lib.splitString "#" config.system.autoUpgrade.flake);
  host = config.networking.hostName;

  check-update = pkgs.writeShellApplication {
    name = "check-update";
    runtimeInputs = with pkgs; [config.nix.package nvd libnotify coreutils gnugrep];
    text = ''
      new=$(nix build --no-link --print-out-paths --refresh \
        "${flake}#nixosConfigurations.${host}.config.system.build.toplevel")
      # The profile, not current-system: specialisations differ.
      current=$(readlink -f /nix/var/nix/profiles/system)
      [ "$new" = "$current" ] && exit 0
      summary=$(nvd diff "$current" "$new" | grep -E '^\[|Closure size' | tail -n 15)
      notify-send --app-name=NixOS --icon=system-software-update \
        "${host}: update built, not applied" \
        "$summary

      Apply: nh os switch '${flake}'"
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

  # Builds only; Greg switches.
  systemd.user.services.check-update = {
    description = "Build the latest ${host} config and notify if it differs";
    serviceConfig.Type = "oneshot";
    script = "${check-update}/bin/check-update";
  };
  systemd.user.timers.check-update = {
    wantedBy = ["timers.target"];
    timerConfig = {
      OnCalendar = "Sun 12:00";
      Persistent = false;
    };
  };
}
