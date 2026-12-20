# Disk-full Pushover and node_exporter, on every NixOS host.
{
  config,
  pkgs,
  vars,
  ...
}: let
  user = vars.user.name;
  disk-alert = pkgs.writeShellApplication {
    name = "disk-alert";
    runtimeInputs = with pkgs; [coreutils gawk gnused curl];
    text = builtins.readFile ./disk-alert.sh;
  };
in {
  systemd.services.disk-alert = {
    description = "Pushover when / passes 90% used";
    environment = {
      HOST = config.networking.hostName;
      SECRETS_FILE = "${config.users.users.${user}.home}/${vars.paths.toolbox}/nixos/secrets/.env";
    };
    serviceConfig = {
      Type = "oneshot";
      # The keys file is the user's, mode 600.
      User = user;
      StateDirectory = "disk-alert";
      ExecStart = "${disk-alert}/bin/disk-alert";
    };
  };
  systemd.timers.disk-alert = {
    wantedBy = ["timers.target"];
    timerConfig.OnCalendar = "*:0/15";
  };

  # Scraped by home-lab's Prometheus on dungeon.
  services.prometheus.exporters.node.enable = true;
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [config.services.prometheus.exporters.node.port];
}
