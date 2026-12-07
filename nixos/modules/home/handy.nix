# Handy's pinned settings; the app owns the rest of its store.
# Rationale: CLAUDE.md → "Voice input".
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.handy;
  store = "${config.home.homeDirectory}/.local/share/com.pais.handy/settings_store.json";

  pins = {
    overlay_style = "live";
    experimental_enabled = true;
    selected_model = "handy-computer/parakeet-unified-en-0.6b-gguf/parakeet-unified-en-0.6b-Q8_0.gguf";
    transcribe_accelerator = cfg.accelerator;
    post_process_enabled = true;
    post_process_provider_id = "custom";
    autostart_enabled = false;
  };

  merge = pkgs.writeText "handy-pin.jq" ''
    .settings += $pins
    | (if $pins.transcribe_accelerator == "cpu" then .settings.transcribe_gpu_device = null else . end)
    | .settings.bindings.transcribe_with_post_process.current_binding = "f18"
    | (.settings.post_process_providers[]? | select(.id == "custom") | .base_url) = "https://llm.grehg2.xyz/v1"
    | .settings.post_process_models.custom = "local-small"
  '';

  pinScript = pkgs.writeShellScript "handy-pin" ''
    export PATH=${lib.makeBinPath [pkgs.jq pkgs.coreutils]}:$PATH
    store=${lib.escapeShellArg store}
    # Handy creates it on first run.
    [ -f "$store" ] || exit 0
    rm -f "$HOME/.config/autostart/Handy.desktop"
    new=$(mktemp "$store.XXXXXX")
    trap 'rm -f "$new"' EXIT
    jq --argjson pins ${lib.escapeShellArg (builtins.toJSON pins)} -f ${merge} "$store" >"$new"
    [ "$(jq -cS . "$new")" = "$(jq -cS . "$store")" ] && exit 0
    mv "$new" "$store"
    # Handy holds settings in memory and would overwrite the edit.
    systemctl --user try-restart handy.service || true
  '';
in {
  options.services.handy.accelerator = lib.mkOption {
    type = lib.types.enum ["auto" "cpu" "gpu"];
    default = "auto";
    description = "Handy's transcription accelerator.";
  };

  config.home.activation.pinHandySettings = lib.hm.dag.entryAfter ["writeBoundary"] ''
    ${pinScript} || echo "WARNING: Handy settings pin failed." >&2
  '';
}
