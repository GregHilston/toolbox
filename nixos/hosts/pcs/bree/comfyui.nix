# Setup and checks: nixos/CLAUDE.md, "ComfyUI on bree".
{
  config,
  lib,
  pkgs,
  vars,
  ...
}: let
  dir = "/home/${vars.user.name}/ComfyUI";
  port = 8188;
in {
  systemd.services.comfyui = {
    description = "ComfyUI";
    wantedBy = ["multi-user.target"];
    after = ["tailscaled.service" "network-online.target"];
    wants = ["network-online.target"];
    # No venv yet: skip, don't crash-loop.
    # Triton builds its launcher stub at run time (torch native ops).
    path = [pkgs.gcc];
    unitConfig = {
      ConditionPathExists = "${dir}/.venv/bin/python";
      OnFailure = "notify-failure@%n.service";
    };
    environment = {
      # Units get no session variables, which nix-ld needs.
      NIX_LD = config.environment.sessionVariables.NIX_LD;
      # nix-ld replaces LD_LIBRARY_PATH; libcuda must ride here.
      NIX_LD_LIBRARY_PATH = "${config.environment.sessionVariables.NIX_LD_LIBRARY_PATH}:/run/opengl-driver/lib";
      # NixOS has no ldconfig for Triton.
      TRITON_LIBCUDA_PATH = "/run/opengl-driver/lib";
    };
    serviceConfig = {
      User = vars.user.name;
      WorkingDirectory = dir;
      # No auth: tailnet only. Restart retries the bind.
      # --disable-smart-memory frees idle VRAM.
      ExecStart = lib.concatStringsSep " " [
        "${dir}/.venv/bin/python -u main.py"
        "--listen ${vars.networking.hosts.bree.tailscale}"
        "--port ${toString port}"
        "--disable-smart-memory"
      ];
      Restart = "on-failure";
      RestartSec = 10;
    };
  };

  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [port];

  # Restart without sudo.
  security.polkit.extraConfig = ''
    polkit.addRule(function (action, subject) {
      if (action.id == "org.freedesktop.systemd1.manage-units" &&
          action.lookup("unit") == "comfyui.service" &&
          subject.user == "${vars.user.name}") {
        return polkit.Result.YES;
      }
    });
  '';
}
