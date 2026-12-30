# A factory heart. Setup: nixos/CLAUDE.md, "Factory heart VM".
{
  config,
  lib,
  pkgs,
  vars,
  ...
}: let
  inherit (vars.networking) hosts tailnet modelGateway;
  inherit (vars.factory) gateKeys;
  # One without a tailnet address waits.
  workers = lib.filter (n: hosts.${n} ? tailscale) vars.factory.workers;
  addresses = map (n: hosts.${n}.tailscale);
  # Only these of Greg's may ssh.
  gregs = ["bree" "moria"];
  gate = "${pkgs.python3}/bin/python3 /home/${vars.user.name}/.auto-factory/engine/src/factory/adapters/moria_gate.py";
  gateLine = name: ''restrict,command="${gate}" ${gateKeys.${name}}'';
  # Real root-owned files: sshd refuses store links.
  gateFile = names: {
    mode = "0444";
    text = lib.concatMapStrings (n: gateLine n + "\n") names;
  };
  # Workers Greg doesn't also sit at.
  pureWorkers = lib.subtractLists gregs workers;
  keyless = lib.filter (n: !(gateKeys ? ${n})) workers;
  admins = addresses gregs ++ [config.custom.limaVm.gateway];
in {
  imports = [
    ../lima/base.nix
    ../../../modules/factory-heart
  ];

  networking.hostName = "factory-heart";
  # It could try every other worker's key.
  assertions = [
    {
      assertion = keyless == [];
      message = "factory.gateKeys lacks: ${toString keyless}";
    }
  ];
  # 4 GB is tight for a rebuild.
  zramSwap.enable = true;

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

  environment.etc =
    lib.listToAttrs (map (n: lib.nameValuePair "ssh/gate_keys.d/${n}" (gateFile [n])) pureWorkers)
    // {"ssh/gate_keys.d/all" = gateFile (lib.attrNames gateKeys);};
  services.openssh = {
    # A run must not add keys to its login.
    authorizedKeysInHomedir = false;
    # Match comes last; the first setting wins.
    extraConfig = lib.mkAfter ''
      ${lib.concatMapStrings (n: ''
          Match Address ${hosts.${n}.tailscale}
            AuthorizedKeysFile /etc/ssh/gate_keys.d/${n}
        '')
        pureWorkers}
      # All but Greg's: workers, and runs here.
      Match Address *,${lib.concatMapStringsSep "," (a: "!${a}") admins}
        AllowUsers ${vars.user.name}
        AuthorizedKeysFile /etc/ssh/gate_keys.d/all
        ForceCommand ${gate}
        DisableForwarding yes
        PermitTTY no
        PermitUserRC no
    '';
  };
  # bree is Greg's and a worker: both.
  users.users.${vars.user.name}.openssh.authorizedKeys.keys =
    [vars.sshKeys.bree vars.sshKeys.moria]
    ++ map gateLine (lib.filter (n: gateKeys ? ${n}) gregs);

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
