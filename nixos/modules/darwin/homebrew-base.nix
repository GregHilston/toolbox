# Shared Homebrew baseline for all Darwin hosts.
#
# homebrew.brews/casks/taps are list options, so each host imports this module
# and *adds* its own host-specific extras on top (the module system concatenates
# the lists). Only this module sets the non-list options (enable, onActivation)
# and the oMLX launchd agent, so hosts never need to repeat them.
{vars, ...}: {
  # Launch omlx LLM inference server at login so pi and other tools can connect.
  # Runs as a user agent (not a system daemon) so it has access to ~/models and ~/.omlx/.
  launchd.user.agents.omlx = {
    command = "/opt/homebrew/bin/omlx serve";
    serviceConfig = {
      RunAtLoad = true;
      KeepAlive = true;
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/omlx.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/omlx.log";
    };
  };

  homebrew = {
    enable = true;

    onActivation = {
      autoUpdate = true;
      # "none" — don't touch packages not declared in the config. Change to
      # "check" once manually-installed brew drift has been cleaned up.
      cleanup = "none";
      upgrade = true;
    };

    taps = [
      "nikitabobko/tap" # AeroSpace
      {
        name = "kaeden/tap";
        clone_target = "https://tangled.org/kaeden.codes/homebrew-tap";
      } # Airband
      {
        name = "jundot/omlx";
        clone_target = "https://github.com/jundot/omlx";
      } # omlx LLM inference server
      # GOTCHA: newer Homebrew enforces a tap-trust check that silently aborts the
      # omlx source build (it builds from source via rust) with NO output — leaving the
      # host stuck on an old version (this is how dungeon got pinned at 0.3.8 while moria
      # was on 0.4.4rc1). If `brew upgrade jundot/omlx/omlx` fails with a bare
      # "build.rb exited with 1", run `brew trust jundot/omlx` once, or upgrade with
      # HOMEBREW_NO_REQUIRE_TAP_TRUST=1. Not a Command Line Tools / OS-version problem.
    ];

    # Common CLI tools — managed via brew rather than nix for easier macOS updates.
    brews = [
      "stow"
      "tmux"
      "just"
      "pandoc"
      "gh"
      "herdr"

      # AI / LLM
      "jundot/omlx/omlx"
      "pi-coding-agent"
    ];

    # Apps every Darwin host gets. Host-specific apps live in each host's config.
    casks = [
      # Core
      "ghostty"
      "herdr-app" # Herdr desktop app; the herdr brew is the TUI
      "t3-code" # its app adds `t3` on first launch
      "firefox"
      "visual-studio-code"
      "zed"
      "1password"
      "1password-cli" # `just secrets` needs `op`

      "claude"

      # Communication
      "slack"

      # Media
      "spotify"
      "vlc"

      # Dev
      "bruno"
      "dbeaver-community"
      "db-browser-for-sqlite"
      "ngrok"

      # Drivers
      "displaylink"

      # Voice input: Caps Lock is the dictation key. Karabiner remaps it to F18
      # (dot/karabiner/). Casks rather than nixpkgs on purpose: macOS TCC
      # permissions key on the binary path, so a nix-store app re-prompts for
      # Microphone/Accessibility on every rebuild. ./fluidvoice.nix dictates
      # on F18; NixOS uses Handy instead (nixos/modules/common/keyd.nix).
      "karabiner-elements"

      # Productivity
      "obsidian"
      "aerospace"
      "localsend"
      "tailscale-app"
      "kaeden/tap/airband" # keeps AirPods 48 kHz stereo while the mic is live
    ];
  };

  # Why the user domain: nixos/CLAUDE.md, Firefox policy.
  system.defaults.CustomUserPreferences."org.mozilla.firefox" = {
    EnterprisePoliciesEnabled = true;
    ExtensionSettings."clipper@obsidian.md" = {
      installation_mode = "force_installed";
      install_url = "https://addons.mozilla.org/firefox/downloads/latest/web-clipper-obsidian/latest.xpi";
    };
  };
}
