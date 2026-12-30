# The internet, plus what each VM names.
{
  config,
  lib,
  ...
}: let
  cfg = config.custom.limaVm;
  inherit (cfg) gateway;
in {
  options.custom.limaVm = {
    gateway = lib.mkOption {
      type = lib.types.str;
      default = "192.168.5.2";
      readOnly = true;
      description = "Lima's user-mode gateway: DNS, and limactl's ssh.";
    };
    allowOut = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
      description = "nftables rules accepted before private ranges are refused.";
    };
    direct = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
      description = "LAN addresses Tailscale may reach without a relay.";
    };
    sshFrom = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
      description = "Addresses that may ssh in, besides Lima.";
    };
  };

  config.networking = {
    useNetworkd = true;
    useDHCP = true;

    nftables = {
      enable = true;
      tables.egress = {
        family = "inet";
        content = ''
          set closed {
            type ipv4_addr
            flags interval
            elements = {
              0.0.0.0/8, 10.0.0.0/8, 100.64.0.0/10, 169.254.0.0/16,
              172.16.0.0/12, 192.0.0.0/24, 192.168.0.0/16, 198.18.0.0/15,
              224.0.0.0/4, 240.0.0.0/4
            }
          }

          chain output {
            type filter hook output priority filter; policy accept;
            oifname "lo" accept
            meta nfproto ipv6 reject with icmpx admin-prohibited
            ct direction reply accept
            ip daddr ${gateway} udp dport { 53, 67 } accept
            ip daddr ${gateway} tcp dport 53 accept
            ${lib.concatStringsSep "\n" cfg.allowOut}
            # Root's sockets only: tailscaled's, not runs'.
            ${lib.concatMapStringsSep "\n" (a: "meta skuid 0 ip daddr ${a} udp dport 41641 accept") cfg.direct}
            ip daddr @closed reject with icmpx admin-prohibited
          }
        '';
      };
    };

    firewall.extraInputRules = ''
      ip saddr { ${lib.concatStringsSep ", " ([gateway] ++ cfg.sshFrom)} } tcp dport 22 accept
    '';
  };
}
