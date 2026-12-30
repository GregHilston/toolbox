# The auto-factory's worker VM on moria. Setup: nixos/CLAUDE.md, "Factory worker VM on moria".
{
  lib,
  vars,
  ...
}: let
  hearts = lib.attrNames vars.factory.hearts;
in {
  imports = [
    ../lima/base.nix
    ./game.nix
    ../../../modules/codex.nix
  ];

  networking.hostName = "moria-worker";

  # Only a heart: never moria, LAN, tailnet.
  custom.limaVm = {
    # ssh, both egress proxies, Dolt.
    allowOut = map (h: "ip daddr ${h} tcp dport { 22, 3128, 3129, 3307 } accept") hearts;
    sshFrom = hearts;
  };
  users.users.${vars.user.name}.openssh.authorizedKeys.keys = lib.attrValues vars.factory.hearts;
  # A run must not add keys to its own login.
  services.openssh.authorizedKeysInHomedir = false;
}
