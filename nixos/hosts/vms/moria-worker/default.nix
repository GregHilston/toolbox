# The auto-factory's worker VM on moria. Setup: nixos/CLAUDE.md, "Factory worker VM on moria".
{
  lib,
  vars,
  ...
}: let
  hearts = lib.attrNames vars.factory.hearts;
  # Greg's machines that may ssh in.
  gregs = ["bree" "moria" "dungeon"];
in {
  imports = [
    ../lima/base.nix
    ./game.nix
    ../../../modules/codex.nix
  ];

  networking.hostName = "moria-worker";

  # Out to hearts only.
  custom.limaVm = {
    # ssh, both egress proxies, Dolt.
    allowOut = map (h: "ip daddr ${h} tcp dport { 22, 3128, 3129, 3307 } accept") hearts;
    # Hearts on this home network.
    direct = [vars.networking.hosts.bree.lanAddress];
    sshFrom = lib.unique (hearts ++ map (n: vars.networking.hosts.${n}.tailscale) gregs);
  };
  users.users.${vars.user.name}.openssh.authorizedKeys.keys =
    lib.unique (lib.attrValues vars.factory.hearts
      ++ lib.filter (k: lib.any (n: lib.hasInfix " ${n}" k) gregs) vars.user.authorizedKeys);
  # A run must not add keys to its own login.
  services.openssh.authorizedKeysInHomedir = false;
}
