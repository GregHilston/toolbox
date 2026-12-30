{
  lib,
  pkgs,
  vars,
  ...
}: let
  user = vars.user.name;
  home = "/Users/${user}";
  port = "8077";
  alias = "lfm3-vl-2b";
  log = "${home}/Library/Logs/camera-vlm.log";
  label = "org.nixos.camera-vlm";

  # LFM Open License v1.0, no login.
  hf = "https://huggingface.co/LiquidAI/LFM3-VL-2B-GGUF/resolve/1add221a5ea6c047fcf1eaaf2d247939d7cf8849";
  model = pkgs.fetchurl {
    url = "${hf}/LFM3-VL-2B-Q6_K.gguf";
    hash = "sha256-ykT4zK/ZBsNZ1gO3RonFCpOeoJm09BTnq4bALdNsJ2k=";
  };
  mmproj = pkgs.fetchurl {
    url = "${hf}/mmproj-LFM3-VL-2B-BF16.gguf";
    hash = "sha256-jnWoivwOajvNY3vsvnIER+oHlJNLe0F6H0LVz+DZwog=";
  };
in {
  # Frigate's descriptions when moria sleeps.
  # Loopback only, no key: containers use host.docker.internal.
  # -lm mmap+mlock: idle weights stay uncompressed.
  launchd.user.agents.camera-vlm = {
    script = "exec ${lib.escapeShellArgs [
      "${pkgs.llama-cpp}/bin/llama-server"
      "-m"
      "${model}"
      "--mmproj"
      "${mmproj}"
      "--alias"
      alias
      "--host"
      "127.0.0.1"
      "--port"
      port
      "-ngl"
      "99"
      "-c"
      "9216"
      "-np"
      "1"
      "--cache-ram"
      "0"
      "-ctxcp"
      "0"
      "-ctk"
      "q8_0"
      "-ctv"
      "q8_0"
      "-lm"
      "mmap+mlock"
      "--reasoning-budget"
      "0"
      "--no-webui"
      "--jinja"
    ]}";
    serviceConfig = {
      RunAtLoad = true;
      KeepAlive = true;
      ThrottleInterval = 30;
      StandardOutPath = log;
      StandardErrorPath = log;
    };
  };

  # launchd holds the log open: only a restart rotates it.
  launchd.user.agents.camera-vlm-restart = {
    script = ''
      mv -f ${log} ${log}.1 || true
      exec /bin/launchctl kickstart -k gui/$(/usr/bin/id -u)/${label}
    '';
    serviceConfig = {
      RunAtLoad = false;
      StartCalendarInterval = [
        {
          Hour = 5;
          Minute = 45;
        }
      ];
      StandardOutPath = "${home}/Library/Logs/camera-vlm-restart.log";
      StandardErrorPath = "${home}/Library/Logs/camera-vlm-restart.log";
    };
  };

  launchd.user.agents.camera-vlm-textfile = {
    serviceConfig = {
      ProgramArguments = [
        "/bin/bash"
        "${home}/${vars.paths.toolbox}/bin/camera-vlm-textfile.sh"
      ];
      RunAtLoad = true;
      StartInterval = 60;
      StandardOutPath = "${home}/Library/Logs/camera-vlm-textfile.log";
      StandardErrorPath = "${home}/Library/Logs/camera-vlm-textfile.log";
    };
  };
}
