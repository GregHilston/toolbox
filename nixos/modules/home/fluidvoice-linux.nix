# FluidVoice's Linux beta replaces Handy on hosts that enable it.
# Rationale: CLAUDE.md → "Voice input".
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.fluidvoice-linux;
  package = pkgs.callPackage ./fluidvoice-linux-package.nix {};
  store = "${config.home.homeDirectory}/.local/share/com.altic.fluidvoice.linux/settings.json";

  pins = {
    active_model_id = "fluid-speech-mini";
    launch_at_login = false;
    share_anonymous_analytics = false;
    activation_mode = cfg.activationMode;
    onboarding_completed = true;
    ai_enhancement_enabled = true;
    ai_enhancement_model_id = "fluid-1.1-pico";
    streaming_preview_enabled = true;
  };

  pinScript = pkgs.writeShellScript "fluidvoice-linux-pin" ''
    set -eu
    export PATH=${lib.makeBinPath [pkgs.jq pkgs.coreutils]}:$PATH
    store=${lib.escapeShellArg store}
    # App-written entries exec the raw AppImage.
    rm -f "$HOME/.local/share/applications/com.altic.fluidvoice.linux.desktop" \
      "$HOME/.config/autostart/FluidVoice.desktop"
    # Handy's autostart would grab F18 too.
    rm -f "$HOME/.config/autostart/Handy.desktop"
    # The app creates it on first run.
    [ -f "$store" ] || exit 0
    new=$(mktemp "$store.XXXXXX")
    trap 'rm -f "$new"' EXIT
    jq --argjson pins ${lib.escapeShellArg (builtins.toJSON pins)} '. += $pins' "$store" >"$new"
    [ "$(jq -cS . "$new")" = "$(jq -cS . "$store")" ] && exit 0
    mv "$new" "$store"
    # The app rewrites from memory otherwise.
    systemctl --user try-restart fluidvoice.service || true
  '';
in {
  options.services.fluidvoice-linux = {
    enable = lib.mkEnableOption "FluidVoice Linux beta dictation";
    activationMode = lib.mkOption {
      type = lib.types.str;
      default = "toggle";
      description = "Stored activation_mode: toggle, hold, or the double-tap id.";
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [package];

    systemd.user.services.fluidvoice = {
      Unit = {
        Description = "FluidVoice, dictation on F18";
        After = ["graphical-session.target"];
        PartOf = ["graphical-session.target"];
        # Switch restarts exit early and stay down.
        X-RestartIfChanged = false;
      };
      Service = {
        # Its dashboard still opens at start (0.0.19).
        ExecStart = "${package}/bin/fluidvoice-linux --from-autostart";
        # Quitting from the tray should stick.
        Restart = "on-failure";
        RestartSec = 2;
      };
      Install.WantedBy = ["graphical-session.target"];
    };

    home.activation.pinFluidvoiceLinuxSettings = lib.hm.dag.entryAfter ["writeBoundary"] ''
      run ${pinScript} || echo "WARNING: FluidVoice settings pin failed." >&2
    '';
  };
}
