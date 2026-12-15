# Lets the user deploy GitHub main on this host, and nothing else.
# The unit takes no input: no flake path, ref or argument from the caller,
# so starting it can only run what is already merged.
{
  config,
  lib,
  pkgs,
  vars,
  ...
}: let
  repo = "github:GregHilston/toolbox";
  host = config.networking.hostName;
  # A live NVIDIA driver swap breaks the session until reboot.
  guardKernel = lib.elem "nvidia" config.services.xserver.videoDrivers;

  deploy = pkgs.writeShellScript "toolbox-deploy" ''
    set -euo pipefail
    export PATH=${lib.makeBinPath [config.nix.package pkgs.coreutils pkgs.jq]}

    # --refresh: the ref is otherwise cached for an hour.
    rev=$(nix flake metadata --refresh --json "${repo}?dir=nixos" | jq -r .revision)
    echo "toolbox-deploy: rev $rev"
    out=$(nix build --no-link --print-out-paths \
      "${repo}/$rev?dir=nixos#nixosConfigurations.${host}.config.system.build.toplevel")

    mode=switch
    ${lib.optionalString guardKernel ''
      for f in kernel kernel-modules; do
        if [ "$(readlink -f "$out/$f")" != "$(readlink -f /run/booted-system/$f)" ]; then
          mode=boot
        fi
      done
    ''}

    nix-env -p /nix/var/nix/profiles/system --set "$out"
    "$out/bin/switch-to-configuration" "$mode"
    echo "toolbox-deploy: $mode of $rev ($out)"
  '';
in {
  systemd.services.toolbox-deploy = {
    description = "Deploy GitHub main to this host";
    wants = ["network-online.target"];
    after = ["network-online.target"];
    # The switch must not restart the unit that runs it.
    restartIfChanged = false;
    stopIfChanged = false;
    environment = config.nix.envVars // {HOME = "/root";};
    serviceConfig = {
      Type = "oneshot";
      ExecStart = deploy;
    };
  };

  security.polkit.extraConfig = ''
    polkit.addRule(function (action, subject) {
      if (action.id == "org.freedesktop.systemd1.manage-units" &&
          action.lookup("unit") == "toolbox-deploy.service" &&
          action.lookup("verb") == "start" &&
          subject.user == "${vars.user.name}") {
        return polkit.Result.YES;
      }
    });
  '';
}
