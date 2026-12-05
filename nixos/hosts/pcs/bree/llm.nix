# Local LLM: Qwen4-35B-A3B on the RTX 3080 (10 GB) with the rest in RAM (64 GB).
#
# Model: https://huggingface.co/Qwen/Qwen4-35B-A3B — a mixture-of-experts model,
# 35B parameters in total but only ~3B active per token, so most of its weights
# (the routed experts) can sit in system RAM while the GPU runs attention.
# Discussion this follows: https://news.ycombinator.com/item?id=50755448 and
# https://unsloth.ai/docs/models/qwen4 (Greg's reading list, 2026-12-04).
#
# Runs from boot; stops while gamemode is on. By hand, no password:
#   systemctl start|stop llama-cpp    # OpenAI API at http://127.0.0.1:8080/v1
{
  inputs,
  pkgs,
  vars,
  ...
}: let
  # Qwen4 support landed in llama.cpp PR #33626 (merged 2026-12-03); the first
  # release with it is v1.1.1. Our main nixpkgs has 0.8.0, so llama.cpp alone
  # comes from the newer `nixpkgs-llama` input.
  # https://github.com/ggml-org/llama.cpp/pull/33626
  pkgsLlama = import inputs.nixpkgs-llama {
    inherit (pkgs.stdenv.hostPlatform) system;
    config.allowUnfree = true;
  };
in {
  services.llama-cpp = {
    enable = true;
    package = pkgsLlama.llama-cpp.override {cudaSupport = true;};
    # The firewall admits only tailscale0 (below).
    host = "0.0.0.0";

    # Each key becomes a llama-server flag: `ctx-size = 131072` -> `--ctx-size 131072`.
    settings = {
      # Unsloth's UD-Q4_K_M quant: 23.7 GB of weights plus an 11.5 GB "engram"
      # (Qwen4's n-gram embedding table), ~35 GB in all, which fits in 64 GB RAM.
      # Fetched by hand: the disk lacks room for hf-repo's second copy.
      # https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF
      model = "/var/cache/llama-cpp/qwen4/Qwen4-35B-A3B-UD-Q4_K_M-00001-of-00002.gguf";
      # The name clients use in API calls (`"model": "qwen4-35b-a3b"`).
      alias = "qwen4-35b-a3b";
      # The image projector isn't needed for coding agents.
      no-mmproj = true;

      # GPU vs RAM split. Left to llama.cpp's `--fit` (on by default): it sizes
      # GPU layers and moves MoE experts to the CPU until the model fits in free
      # VRAM with a 1 GB margin. Setting -ngl, --n-cpu-moe *or* -ot by hand turns
      # --fit off: Unsloth's `-ot per_layer_token_embd=CPU` did, and the load then
      # tried to put 22 GB on the GPU (tested on bree 2026-12-04). Measured: --fit
      # uses ~7.4 GB of the 3080, total VRAM ~9 GB with the desktop.
      # Memory-map the file and read the engram (per-layer embeddings) lazily,
      # one row per token, as Unsloth advises: it stays in RAM, and the model
      # loads in ~5 s.
      load-mode = "mmap";
      lazy-mode = "on";

      # Only 10 of Qwen4's 40 layers use full attention, so the KV cache is
      # small (~1.3 GB at 128k with q8_0): long context is cheap.
      ctx-size = 131072;
      cache-type-k = "q8_0";
      cache-type-v = "q8_0";
      flash-attn = "on";
      # One agent stream at a time; less state memory.
      parallel = 1;

      # Prefill streams the RAM-resident experts over PCIe once per ubatch, so
      # bigger ubatches prefill faster. Measured on bree 2026-12-05 (8k / 32k
      # prompts): ub 512 305 / 310 tok/s, ub 4096 1208 / 1209; decode stays
      # ~34 tok/s. A 4096 draft ubatch made --fit push experts off the GPU
      # (decode 13 tok/s), so the MTP draft keeps 512. VRAM 9.0 GB with desktop.
      # Tried and dropped: --fit-target 512, --moe-cache-mib (OOM in prefill
      # at sizes that help), performance governor, UD-IQ4_XS (+13%, under 15%).
      batch-size = 4096;
      ubatch-size = 4096;
      spec-draft-n-ubatch = 512;

      # Multi-token prediction: Qwen4 ships a draft head inside every quant.
      # Unsloth found depth 2 fastest with the whole model on the GPU; with the
      # experts in RAM, depth 1 won on bree (2026-12-04, 400-token coding prompt):
      #   no MTP 33.2 tok/s, depth 2 29-36 tok/s (noisy), depth 1 35.8 tok/s.
      spec-type = "draft-mtp";
      spec-draft-n-max = 1;

      # Chat template from the GGUF; needed for tool calling.
      jinja = true;
      # The 5800X's 8 physical cores; SMT threads don't help decode.
      threads = 8;

      # Qwen's recommended sampling for thinking mode (the default).
      # https://huggingface.co/Qwen/Qwen4-35B-A3B
      temp = 1.0;
      top-p = 0.95;
      top-k = 20;
      min-p = 0;
    };
  };

  # gamemode start/stop bursts tripped the default 5-in-10s.
  systemd.services.llama-cpp.unitConfig = {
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
