# The T3 Code server the phone app pairs with. Pairing: nixos/CLAUDE.md, "T3 Code".
{
  lib,
  vars,
  ...
}: let
  home = "/home/${vars.user.name}";
  port = 3773;
in {
  systemd.services.t3code-server = {
    description = "T3 Code server";
    wantedBy = ["multi-user.target"];
    after = ["tailscaled.service" "network-online.target"];
    wants = ["network-online.target"];
    environment.PATH = lib.mkForce "${home}/.local/bin:/etc/profiles/per-user/${vars.user.name}/bin:/run/current-system/sw/bin";
    serviceConfig = {
      User = vars.user.name;
      WorkingDirectory = "${home}/Git";
      # The desktop app stops servers in its home.
      ExecStart = "/run/current-system/sw/bin/t3 serve --host ${vars.networking.hosts.bree.tailscale} --port ${toString port} --base-dir ${home}/.t3-server ${home}/Git";
      # Also retries the bind until Tailscale is up.
      Restart = "always";
      RestartSec = 10;
    };
  };

  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [port];
}
