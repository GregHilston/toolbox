# What the VM may reach: the internet and bree, never moria, the LAN or the tailnet.
{vars, ...}: let
  bree = vars.networking.hosts.bree.tailscale;
  # Lima's fixed user-mode gateway; it also serves DNS.
  gateway = "192.168.5.2";
in {
  networking = {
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
            # ssh, both egress proxies, Dolt.
            ip daddr ${bree} tcp dport { 22, 3128, 3129, 3307 } accept
            ip daddr @closed reject with icmpx admin-prohibited
          }
        '';
      };
    };

    # ssh: bree, and Lima from moria.
    firewall.extraInputRules = ''
      ip saddr { ${gateway}, ${bree} } tcp dport 22 accept
    '';
  };
}
