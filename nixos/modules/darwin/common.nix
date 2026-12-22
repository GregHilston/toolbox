{
  config,
  lib,
  vars,
  pkgs,
  ...
}: let
  basePackages = import ../../config/base-packages.nix pkgs;
  # Vorssaint's command bar takes ⌘Space there.
  spotlightOn = !config.services.vorssaint.enable;
in {
  imports = [./vorssaint.nix ./nix-cache.nix ./time-machine.nix ./t3code-policy.nix ../codex.nix];
  services.vorssaint.enable = true;

  # Let Determinate manage the Nix daemon; disable nix-darwin's nix management
  nix.enable = false;

  # Determinate's GC never frees old generations.
  launchd.daemons.nh-clean = {
    serviceConfig = {
      ProgramArguments = ["${pkgs.nh}/bin/nh" "clean" "all" "--keep-since" "4d" "--keep" "5"];
      EnvironmentVariables.PATH = "/nix/var/nix/profiles/default/bin:/usr/bin:/bin";
      StartCalendarInterval = [
        {
          Weekday = 0;
          Hour = 3;
          Minute = 17;
        }
      ];
      StandardOutPath = "/var/log/nh-clean.log";
      StandardErrorPath = "/var/log/nh-clean.log";
    };
  };

  # nixpkgs overlays + allowUnfree come from the shared nixpkgsModule in
  # flake-modules/hosts.nix.

  # Primary user (required for system.defaults, homebrew, etc.)
  system.primaryUser = vars.user.name;

  # User setup
  users.users.${vars.user.name} = {
    home = "/Users/${vars.user.name}";
    shell = pkgs.${vars.user.packages.shell};
    openssh.authorizedKeys.keys = vars.user.authorizedKeys;
  };

  # System packages (CLI tools available system-wide).
  # The baseline is shared with NixOS via config/base-packages.nix.
  environment = {
    inherit (basePackages) systemPackages;

    variables = {
      EDITOR = "nvim";
    };
  };

  # macOS system preferences (declarative)
  system.defaults = {
    dock = {
      autohide = true;
      show-recents = false;
      mru-spaces = false;
      minimize-to-application = true;
      # Disable the bottom-right hot corner (defaults to Quick Note, which opens
      # the Notes app when the cursor hits that corner). 1 = Disabled, 14 = Quick Note.
      wvous-br-corner = 1;
      # NOTE: Finder is intentionally omitted — macOS always pins it to the far
      # left automatically. Listing /System/Applications/Finder.app produces a
      # second, broken "?" tile.
      persistent-apps = [
        "/Applications/Firefox.app"
        "/Applications/Ghostty.app"
        "/Applications/Slack.app"
        "/Applications/Obsidian.app"
        "/Applications/Visual Studio Code.app"
        "/Applications/Bruno.app"
      ];
    };

    finder = {
      AppleShowAllExtensions = true;
      FXPreferredViewStyle = "Nlsv"; # List view
      ShowPathbar = true;
      ShowStatusBar = true;
      _FXShowPosixPathInTitle = true;
    };

    NSGlobalDomain = {
      ApplePressAndHoldEnabled = false; # repeat key on hold instead of accent picker
      AppleShowAllExtensions = true;
      AppleInterfaceStyle = "Dark";
      InitialKeyRepeat = 15;
      KeyRepeat = 2;
      NSAutomaticCapitalizationEnabled = false;
      NSAutomaticSpellingCorrectionEnabled = false;
      "com.apple.swipescrolldirection" = false; # Disable natural scrolling
    };

    trackpad = {
      Clicking = true;
      TrackpadRightClick = true;
      TrackpadThreeFingerDrag = false; # false = three fingers used for Mission Control gestures (swipe up, switch spaces); true = three fingers drag windows/select text
    };

    screencapture = {
      location = "/Users/${vars.user.name}/Pictures/screenshots";
    };

    # Disable the ⌘M "Minimize" shortcut globally by remapping the Minimize
    # menu item to an obscure chord (Ctrl+Option+Shift+M). ⌘M is then bound to
    # nothing and does nothing. No typed NSUserKeyEquivalents option exists in
    # this nix-darwin, so we use CustomUserPreferences against the global domain.
    # Chord encoding: @=Cmd, ~=Option, ^=Control, $=Shift.
    CustomUserPreferences = {
      NSGlobalDomain = {
        NSUserKeyEquivalents = {
          "Minimize" = "~^$m";
        };
      };
    };
  };

  # Power management - display sleep timeout (in minutes)
  power.sleep.display = 5;

  # Touch ID for sudo.
  #
  # `reattach` pulls in pam_reattach, which reattaches the auth attempt to the
  # user's GUI bootstrap session. Without it pam_tid.so cannot reach the Touch ID
  # UI from inside tmux/screen and silently falls back to a typed password — and
  # `just deploy` is normally run from tmux. Harmless on headless dungeon.
  security.pam.services.sudo_local = {
    touchIdAuth = true;
    reattach = true;
  };

  # Timezone
  time.timeZone = vars.system.timeZone;

  # Ensure screenshot directory exists
  system.activationScripts.preActivation.text = ''
    mkdir -p /Users/${vars.user.name}/Pictures/screenshots
  '';

  # Post-activation reminder for manual setup steps
  system.activationScripts.postActivation.text = ''
    # Runs before /run/current-system moves to the new generation.
    if [ -e /run/current-system ]; then
      ${pkgs.nvd}/bin/nvd --nix-bin-dir=/nix/var/nix/profiles/default/bin diff /run/current-system "$systemConfig" || true
    fi

    echo ""
    echo "NOTE: There are manual steps that may need to be applied for an initial setup."
    echo "      See nixos/modules/darwin/README.md"
    echo ""

    # Reduce spacing between menu bar icons to fit more items
    # https://news.ycombinator.com/item?id=47618946
    defaults -currentHost write -globalDomain NSStatusItemSpacing -int 2
    defaults -currentHost write -globalDomain NSStatusItemSelectionPadding -int 2

    # Spotlight on ⌘Space, unless Vorssaint owns it.
    # -dict-add keeps other shortcuts.
    (
      set -eu
      as_user() { launchctl asuser "$(id -u -- ${vars.user.name})" sudo --user=${vars.user.name} -- "$@"; }
      as_user /usr/bin/defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add 64 \
        '<dict><key>enabled</key><${lib.boolToString spotlightOn}/><key>value</key><dict><key>parameters</key><array><integer>32</integer><integer>49</integer><integer>1048576</integer></array><key>type</key><string>standard</string></dict></dict>'
      as_user /System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u
    ) || echo "WARNING: could not set Spotlight's ⌘Space; continuing." >&2
  '';

  # Enable zsh system-wide so nix-darwin registers it as a valid shell.
  # The actual shell config is stow-managed (dot/zsh/.zshrc).
  programs.zsh.enable = true;

  # nix-darwin state version
  system.stateVersion = 6;
}
