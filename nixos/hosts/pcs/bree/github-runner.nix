# Setup, isolation and token rotation: nixos/CLAUDE.md, "GitHub Actions runners".
{pkgs, ...}: let
  # Root-only, not in git.
  tokenFile = "/etc/github-runner-token";
in {
  services.github-runners.bree = {
    enable = true;
    url = "https://github.com/GregHilston/grehg-and-jesse-make-a-game";
    inherit tokenFile;
    name = "bree";
    # Defaults add self-hosted, Linux and X64.
    extraLabels = ["bree"];
    replace = true;
    # A clean state and work dir for every job.
    ephemeral = true;
    extraPackages = with pkgs; [
      binutils
      curl
      diffutils
      file
      findutils
      gawk
      getconf
      gh
      gnugrep
      gnused
      just
      python3
      unzip
      zip
    ];
  };

  systemd.services.github-runner-bree = {
    # Skip, don't crash-loop, until the token is placed.
    unitConfig.ConditionPathExists = tokenFile;
    serviceConfig = {
      # Off LAN and tailnet; co-op needs loopback.
      IPAddressDeny = ["10.0.0.0/8" "172.16.0.0/12" "192.168.0.0/16" "100.64.0.0/10" "169.254.0.0/16" "fc00::/7" "fe80::/10"];
      # Tailscale's resolver is bree's only DNS.
      IPAddressAllow = ["100.100.100.100" "fd7a:115c:a1e0::53"];
    };
  };
}
