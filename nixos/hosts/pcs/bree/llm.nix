# Local LLM: Qwen4-35B-A3B on the RTX 3080 (10 GB) with the rest in RAM (64 GB).
#
# Model: https://huggingface.co/Qwen/Qwen4-35B-A3B — a mixture-of-experts model,
# 35B parameters in total but only ~3B active per token, so most of its weights
# (the routed experts) can sit in system RAM while the GPU runs attention.
# Discussion this follows: https://news.ycombinator.com/item?id=50755448 and
# https://unsloth.ai/docs/models/qwen4 (Greg's reading list, 2026-12-04).
#
# Start/stop by hand (no password, see the polkit rule below):
#   systemctl start llama-cpp    # OpenAI API at http://127.0.0.1:8080/v1
#   systemctl stop llama-cpp     # before gaming: frees the VRAM it holds
{
  inputs,
  lib,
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

    # Each key becomes a llama-server flag: `ctx-size = 131072` -> `--ctx-size 131072`.
    settings = {
      # Unsloth's UD-Q4_K_M quant: 23.7 GB of weights plus an 11.5 GB "engram"
      # (Qwen4's n-gram embedding table), ~35 GB in all, which fits in 64 GB RAM.
      # Downloaded into /var/cache/llama-cpp on first start.
      # https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF
      hf-repo = "unsloth/Qwen4-35B-A3B-GGUF:UD-Q4_K_M";
      # The name clients use in API calls (`"model": "qwen4-35b-a3b"`).
      alias = "qwen4-35b-a3b";
      # The image projector isn't needed for coding agents.
      no-mmproj = true;

      # GPU vs RAM split. Left to llama.cpp's `--fit` (on by default): it sizes
      # GPU layers and moves MoE experts to the CPU until the model fits in free
      # VRAM with a 1 GB margin. Setting -ngl or --n-cpu-moe by hand turns --fit
      # off; that is what made the first attempt run out of VRAM.
      # The engram is read one row per token, so it stays in RAM, never VRAM:
      override-tensor = "per_layer_token_embd=CPU";
      # Memory-map the file (Unsloth's advice) so the engram pages in on demand
      # instead of being copied up front.
      load-mode = "mmap";

      # Only 10 of Qwen4's 40 layers use full attention, so the KV cache is
      # small (~1.3 GB at 128k with q8_0): long context is cheap.
      ctx-size = 131072;
      cache-type-k = "q8_0";
      cache-type-v = "q8_0";
      flash-attn = "on";
      # One agent stream at a time; less state memory.
      parallel = 1;

      # Multi-token prediction: Qwen4 ships a draft head inside every quant.
      # Depth 2 was fastest in Unsloth's tests (~1.2-1.4x on GPU).
      spec-type = "draft-mtp";
      spec-draft-n-max = 2;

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

  # Off at boot: a loaded model holds most of the GPU, which games need.
  systemd.services.llama-cpp.wantedBy = lib.mkForce [];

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
