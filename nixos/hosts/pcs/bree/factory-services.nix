# Setup and removal: nixos/CLAUDE.md, "The factory's services".
{
  pkgs,
  vars,
  ...
}: let
  engine = "/home/${vars.user.name}/.auto-factory/engine/systemd";
  units = [
    "auto-factory.target"
    "auto-factory-dolt.service"
    "auto-factory-dispatch.service"
    "auto-factory-train.service"
    "auto-factory-watch.service"
    "auto-factory-t3.service"
  ];
  t3-factory = pkgs.callPackage ./t3-factory-package.nix {};
in {
  systemd.packages = [
    (pkgs.runCommand "auto-factory-units" {} ''
      mkdir -p $out/lib/systemd/user
      for unit in ${toString units}; do
        ln -s ${engine}/$unit $out/lib/systemd/user/$unit
      done
    '')
  ];

  # Pinned, and never on Greg's `t3`.
  environment.systemPackages = [t3-factory];
  # Buildable alone, without a deploy.
  system.build.t3-factory = t3-factory;

  # Its T3 server, tailnet only.
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [3774];
}
