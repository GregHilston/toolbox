# Qwen4-35B-A3B on the 3080: attention on GPU, experts in RAM.
# Tuning history and sources: Greg's note qwen4-llama-cpp-tuning-bree.
#
# Runs from boot; stops while gamemode is on. By hand, no password:
#   systemctl start|stop llama-cpp    # OpenAI API at http://127.0.0.1:8080/v1
{
  config,
  inputs,
  pkgs,
  vars,
  ...
}: let
  # Main nixpkgs' llama.cpp predates Qwen4 support.
  pkgsLlama = import inputs.nixpkgs-llama {
    inherit (pkgs.stdenv.hostPlatform) system;
    config.allowUnfree = true;
  };
  # Root-only, not in git: `openssl rand -hex 32 > file; chmod 600`.
  keyFile = "/etc/llama-cpp-api-key";
in {
  services.llama-cpp = {
    enable = true;
    package = pkgsLlama.llama-cpp.override {cudaSupport = true;};

    # Each key becomes a llama-server flag: `ctx-size = 131072` -> `--ctx-size 131072`.
    settings = {
      # LAN trusted; tailnet gets 8080 (below).
      host = "0.0.0.0";
      # /health stays open for gamemode and the gateway.
      api-key-file = "/run/credentials/llama-cpp.service/api-key";
      # Fetched by hand: disk lacks room for hf-repo.
      model = "/var/cache/llama-cpp/qwen4/Qwen4-35B-A3B-UD-Q4_K_M-00001-of-00002.gguf";
      alias = "qwen4-35b-a3b";
      no-mmproj = true;

      # Never set -ngl, -ot or --n-cpu-moe: they disable --fit.
      # Engram stays in RAM, read lazily.
      load-mode = "mmap";
      lazy-mode = "on";

      ctx-size = 131072;
      cache-type-k = "q8_0";
      cache-type-v = "q8_0";
      flash-attn = "on";
      # One agent stream; saves state memory.
      parallel = 1;

      # Prefill streams RAM experts once per ubatch.
      batch-size = 4096;
      ubatch-size = 4096;
      # Keeps decode speed with ubatch 4096.
      spec-draft-n-ubatch = 512;

      # Depth 1 beats 2 with experts in RAM.
      spec-type = "draft-mtp";
      spec-draft-n-max = 1;

      # Needed for tool calling.
      jinja = true;
      # Physical cores only; SMT doesn't help decode.
      threads = 8;

      # Qwen's recommended thinking-mode sampling.
      temp = 1.0;
      top-p = 0.95;
      top-k = 20;
      min-p = 0;
    };
  };

  # DynamicUser can't read a root-only file directly.
  systemd.services.llama-cpp.serviceConfig.LoadCredential = "api-key:${keyFile}";

  systemd.services.llama-cpp.unitConfig = {
    # Skip, don't crash-loop, without the GGUF or the key (fails closed).
    ConditionPathExists = [config.services.llama-cpp.settings.model keyFile];
    # Gamemode bursts trip the default limit.
    StartLimitIntervalSec = 60;
    StartLimitBurst = 30;
  };

  # The LiteLLM gateway on dungeon calls it.
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [8080];

  # Games need the VRAM the model holds.
  programs.gamemode.settings.custom = {
    start = "${pkgs.systemd}/bin/systemctl stop llama-cpp";
    end = "${pkgs.systemd}/bin/systemctl start --no-block llama-cpp";
  };

  # Steam games skip gamemode; catch Steam's reaper.
  systemd.user.services.steam-gamemode = {
    description = "Put Steam games in gamemode";
    wantedBy = ["graphical-session.target"];
    partOf = ["graphical-session.target"];
    path = [pkgs.procps pkgs.glib];
    script = ''
      seen=" "
      while sleep 5; do
        for pid in $(pgrep -f '/reaper SteamLaunch AppId='); do
          case "$seen" in *" $pid "*) continue ;; esac
          seen="$seen$pid "
          # gamemoded forgets dead pids itself.
          gdbus call --session --dest com.feralinteractive.GameMode \
            --object-path /com/feralinteractive/GameMode \
            --method com.feralinteractive.GameMode.RegisterGame "$pid" || true
        done
      done
    '';
  };

  # Lets Greg start/stop it without sudo (and from a Stream Deck button).
  security.polkit.extraConfig = ''
    polkit.addRule(function (action, subject) {
      if (action.id == "org.freedesktop.systemd1.manage-units" &&
          action.lookup("unit") == "llama-cpp.service" &&
          subject.user == "${vars.user.name}") {
        return polkit.Result.YES;
      }
    });
  '';
}
