# Qwen3.6-35B-A3B on the 3080, experts in RAM.
{
  lib,
  pkgs,
  vars,
  ...
}: {
  services.llama-cpp = {
    enable = true;
    package = pkgs.llama-cpp.override {cudaSupport = true;};
    settings = {
      # Downloads into LLAMA_CACHE on first start.
      hf-repo = "unsloth/Qwen3.6-35B-A3B-GGUF:UD-Q4_K_XL";
      alias = "qwen36-35b-a3b";
      jinja = true;
      ctx-size = 65536;
      n-gpu-layers = 99;
      # Lower until it runs out of VRAM, then add 2.
      n-cpu-moe = 30;
      flash-attn = "on";
      cache-type-k = "q8_0";
      cache-type-v = "q8_0";
      threads = 8;
      temp = 0.6;
      top-p = 0.95;
      top-k = 20;
      min-p = 0;
    };
  };

  # Holds ~9 GB VRAM; start it only when wanted.
  systemd.services.llama-cpp.wantedBy = lib.mkForce [];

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
