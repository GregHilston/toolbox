{
  lib,
  pkgs,
  vars,
  ...
}: let
  policy = import ../../config/t3code-policy.nix pkgs;
in {
  system.activationScripts.postActivation.text = lib.mkAfter ''
    (
      dest="/Library/Application Support/T3Code/policy.json"
      agent="gui/$(id -u -- ${vars.user.name})/org.nixos.t3code-server"
      if ! cmp -s ${policy} "$dest"; then
        install -d -o root -g wheel -m 755 "$(dirname "$dest")" &&
          install -o root -g wheel -m 644 ${policy} "$dest" || exit 1
        # T3 reads the policy only at start.
        if launchctl print "$agent" >/dev/null 2>&1; then
          launchctl kickstart -k "$agent"
        fi
      fi
    ) || echo "WARNING: T3 Code's policy was not applied; install it or restart its server."
  '';
}
