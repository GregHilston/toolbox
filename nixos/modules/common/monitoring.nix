{
  config,
  lib,
  pkgs,
  vars,
  ...
}: let
  user = vars.user.name;
  host = config.networking.hostName;
  # foundation's address belongs to Windows.
  tailnetIp =
    if config.services.tailscale.enable
    then vars.networking.hosts.${host}.tailscale or null
    else null;
  disk-alert = pkgs.writeShellApplication {
    name = "disk-alert";
    runtimeInputs = with pkgs; [coreutils gawk gnused curl];
    text = builtins.readFile ./disk-alert.sh;
  };
in
  lib.mkMerge [
    {
      systemd.services.disk-alert = {
        description = "Pushover when / passes 90% used";
        environment = {
          HOST = host;
          SECRETS_FILE = "${config.users.users.${user}.home}/${vars.paths.toolbox}/nixos/secrets/.env";
        };
        serviceConfig = {
          Type = "oneshot";
          # Only the user can read the keys.
          User = user;
          StateDirectory = "disk-alert";
          TimeoutStartSec = "2min";
          ExecStart = "${disk-alert}/bin/disk-alert";
        };
      };
      systemd.timers.disk-alert = {
        wantedBy = ["timers.target"];
        timerConfig.OnCalendar = "*:0/15";
      };
    }

    # Some hosts trust the LAN or have no firewall.
    (lib.mkIf (tailnetIp != null) {
      services.prometheus.exporters.node = {
        enable = true;
        listenAddress = tailnetIp;
      };
      # Retries until tailscaled holds the address.
      systemd.services.prometheus-node-exporter = {
        after = ["tailscaled.service"];
        wants = ["tailscaled.service"];
        serviceConfig.RestartSec = "10s";
      };
      networking.firewall.interfaces.tailscale0.allowedTCPPorts = [config.services.prometheus.exporters.node.port];
    })
  ]
