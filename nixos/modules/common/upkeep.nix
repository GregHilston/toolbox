# Weekly housekeeping and switch diffs, shared by every NixOS host.
{
  config,
  lib,
  pkgs,
  ...
}: {
  # Plain prune is not enough: stopped builds keep every old image.
  virtualisation.docker.autoPrune = lib.mkIf config.virtualisation.docker.enable {
    enable = true;
    dates = lib.mkDefault "Sun 04:00";
    flags = lib.mkDefault ["--all" "--filter" "until=168h"];
  };

  # Agent scratch ages out; the rest of /tmp is live.
  systemd.tmpfiles.rules = ["d /tmp/agent 1777 root root 7d"];

  # A build must not die on a full disk; bree sets larger.
  nix.settings = {
    min-free = lib.mkDefault (2 * 1024 * 1024 * 1024);
    max-free = lib.mkDefault (10 * 1024 * 1024 * 1024);
  };

  # bree's / filled with no warning.
  services.journald.settings.Journal.SystemMaxUse = lib.mkDefault "1G";

  nix.optimise.automatic = lib.mkDefault true;

  # Old kernels fill a small boot partition.
  boot.loader = {
    systemd-boot.configurationLimit = lib.mkDefault 10;
    grub.configurationLimit = lib.mkDefault 10;
  };

  # Shows what each switch changed, autoUpgrade included.
  system.activationScripts.diff = {
    supportsDryActivation = true;
    text = ''
      if [[ -e /run/current-system ]]; then
        ${pkgs.nvd}/bin/nvd --nix-bin-dir=${config.nix.package}/bin diff /run/current-system "$systemConfig" || true
      fi
    '';
  };
}
