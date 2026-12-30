# A factory heart. Setup: nixos/CLAUDE.md, "Factory heart VM".
{
  config,
  lib,
  pkgs,
  vars,
  ...
}: let
  inherit (vars.networking) hosts tailnet modelGateway;
  # One without a tailnet address waits.
  workers = lib.filter (n: hosts.${n} ? tailscale) vars.factory.workers;
  addresses = map (n: hosts.${n}.tailscale);
  # Only these of Greg's may ssh.
  gregs = ["bree" "moria"];
in {
  imports = [
    ../lima/base.nix
    ../../../modules/factory-heart
  ];

  networking.hostName = "factory-heart";

  custom.limaVm = {
    allowOut =
      map (a: "ip daddr ${a} tcp dport 22 accept") (addresses workers)
      # The proxy dials these for pi runs.
      ++ [
        "ip daddr ${modelGateway.tailscale} tcp dport 443 accept"
        "ip daddr { ${lib.concatStringsSep ", " (addresses ["bree" "moria"])} } tcp dport 8188 accept"
      ];
    # Workers ssh in too, for the gate.
    sshFrom = addresses (lib.unique (gregs ++ workers));
  };
  # No MagicDNS here, and ssh uses names.
  networking.hosts =
    lib.listToAttrs (map (n: lib.nameValuePair hosts.${n}.tailscale ["${n}.${tailnet}"]) workers)
    # Other DNS gives it a LAN address.
    // {${modelGateway.tailscale} = [modelGateway.domain];};
  # The box proxy, and Greg's T3 server.
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [3129 3773];

  # Gate keys also land in ~/.ssh/authorized_keys.
  users.users.${vars.user.name}.openssh.authorizedKeys.keys =
    lib.filter (k: lib.any (n: lib.hasInfix " ${n}" k) gregs) vars.user.authorizedKeys;

  # Dolt's unit can't: the user isn't operator.
  systemd.services.factory-dolt-serve = {
    wantedBy = ["multi-user.target"];
    after = ["tailscaled.service"];
    path = [config.services.tailscale.package];
    # Retries until someone logs the VM in.
    script = "until timeout 20 tailscale serve --bg --tcp 3307 tcp://127.0.0.1:3307; do sleep 30; done";
  };

  home-manager.users.${vars.user.name} = {
    # The engine reaches workers by ssh alias.
    imports = [../../../modules/programs/tui/ssh.nix];
    home.packages = [pkgs.gh];
    # Project origins are https; gh logs in.
    programs.git.settings.credential."https://github.com".helper = ["" "!${lib.getExe pkgs.gh} auth git-credential"];
  };
}
