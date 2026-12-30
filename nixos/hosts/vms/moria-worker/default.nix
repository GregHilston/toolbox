# The auto-factory's worker VM on moria. Setup: nixos/CLAUDE.md, "Factory worker VM on moria".
{
  lib,
  vars,
  ...
}: let
  bree = vars.networking.hosts.bree.tailscale;
in {
  imports = [
    ../lima/base.nix
    ./game.nix
    ../../../modules/codex.nix
  ];

  networking.hostName = "moria-worker";

  # Only bree: never moria, LAN, tailnet.
  custom.limaVm = {
    # ssh, both egress proxies, Dolt.
    allowOut = ["ip daddr ${bree} tcp dport { 22, 3128, 3129, 3307 } accept"];
    sshFrom = [bree];
  };
  users.users.${vars.user.name}.openssh.authorizedKeys.keys = lib.filter (lib.hasSuffix " bree") vars.user.authorizedKeys;
  # A run must not add keys to its own login.
  services.openssh.authorizedKeysInHomedir = false;
}
