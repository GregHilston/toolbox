# Lets the user deploy GitHub main on this Mac, and nothing else.
# The sudoers line names one store path with no arguments (`""`), so the
# caller supplies no flake, ref or flag. moria only: dungeon serves live.
{
  pkgs,
  vars,
  ...
}: let
  flake = "github:GregHilston/toolbox?dir=nixos";

  deploy = pkgs.writeShellScript "toolbox-deploy-root" ''
    set -euo pipefail
    export PATH=/run/current-system/sw/bin:/nix/var/nix/profiles/default/bin:/usr/bin:/bin
    exec darwin-rebuild switch --flake "${flake}#moria"
  '';
in {
  environment.etc."toolbox-deploy-root".source = deploy;

  security.sudo.extraConfig = ''
    ${vars.user.name} ALL=(root) NOPASSWD: ${deploy} ""
  '';
}
