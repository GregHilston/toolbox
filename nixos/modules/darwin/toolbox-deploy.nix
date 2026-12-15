# Lets the user deploy GitHub main on this Mac, and nothing else.
# The sudoers line names one store path with no arguments (`""`), so the
# caller supplies no flake, ref or flag. moria only: dungeon serves live.
{
  pkgs,
  vars,
  ...
}: let
  repo = "github:GregHilston/toolbox";

  deploy = pkgs.writeShellScript "toolbox-deploy-root" ''
    set -euo pipefail
    export PATH=${pkgs.jq}/bin:/run/current-system/sw/bin:/nix/var/nix/profiles/default/bin:/usr/bin:/bin
    # sudo keeps the caller's HOME on macOS.
    export HOME=/var/root
    unset XDG_CONFIG_HOME NIX_CONFIG NIX_USER_CONF_FILES

    # --refresh: the ref is otherwise cached for an hour.
    rev=$(nix flake metadata --refresh --json "${repo}?dir=nixos" | jq -r .revision)
    echo "toolbox-deploy: rev $rev"
    exec darwin-rebuild switch --flake "${repo}/$rev?dir=nixos#moria"
  '';
in {
  environment.etc."toolbox-deploy-root".source = deploy;

  security.sudo.extraConfig = ''
    ${vars.user.name} ALL=(root) NOPASSWD: ${deploy} ""
  '';
}
