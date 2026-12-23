# The T3 Code server the phone app pairs with. Pairing: nixos/CLAUDE.md, "T3 Code".
{
  config,
  lib,
  vars,
  ...
}: let
  home = "/home/${vars.user.name}";
  port = 3773;
in {
  imports = [../../../modules/common/t3code-policy.nix];

  systemd.services.t3code-server = {
    description = "T3 Code server";
    wantedBy = ["multi-user.target"];
    after = ["tailscaled.service" "network-online.target"];
    wants = ["network-online.target"];
    # T3 reads the policy only at start.
    restartTriggers = [config.environment.etc."t3code/policy.json".source];
    unitConfig.OnFailure = "notify-failure@%n.service";
    environment = {
      PATH = lib.mkForce "${home}/.local/bin:/etc/profiles/per-user/${vars.user.name}/bin:/run/current-system/sw/bin";
      # Units get no session variables, which nix-ld needs.
      inherit (config.environment.sessionVariables) NIX_LD NIX_LD_LIBRARY_PATH;
    };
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

  # Restart without sudo.
  security.polkit.extraConfig = ''
    polkit.addRule(function (action, subject) {
      if (action.id == "org.freedesktop.systemd1.manage-units" &&
          action.lookup("unit") == "t3code-server.service" &&
          subject.user == "${vars.user.name}") {
        return polkit.Result.YES;
      }
    });
  '';
}
