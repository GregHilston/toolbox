# ComfyUI for the auto-factory's card and concept art. Nix owns the unit; the
# install (clone, venv, models) is `just comfyui-setup`, as on moria.
# Setup and checks: CLAUDE.md → "ComfyUI on bree".
{
  lib,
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
    # Skip, don't crash-loop, until `just comfyui-setup` has run.
    unitConfig.ConditionPathExists = "${dir}/.venv/bin/python";
    environment = {
      # libcuda lives here; the venv's torch wheels bring the rest.
      LD_LIBRARY_PATH = "/run/opengl-driver/lib";
      # Triton shells out to ldconfig, which NixOS lacks.
      TRITON_LIBCUDA_PATH = "/run/opengl-driver/lib";
    };
    serviceConfig = {
      User = vars.user.name;
      WorkingDirectory = dir;
      # Tailnet only: ComfyUI has no authentication. The bind fails until
      # tailscale has the address, and Restart retries.
      # --disable-smart-memory unloads models to RAM after each job, so an idle
      # ComfyUI leaves VRAM to the LLM and to games.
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

  # Greg restarts it, as with llama-cpp, without sudo.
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
