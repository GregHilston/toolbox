{
  config,
  lib,
  pkgs,
  vars,
  ...
}: {
  # Stray [user] in ~/.gitconfig silently wins.
  home.activation.warnStrayGitIdentity = lib.hm.dag.entryAfter ["writeBoundary"] ''
    (
      git=${lib.getExe config.programs.git.package}
      want_name=${lib.escapeShellArg config.programs.git.settings.user.name}
      want_email=${lib.escapeShellArg config.programs.git.settings.user.email}
      for f in "$HOME/.gitconfig" "$HOME"/Git/*/.git/config; do
        [ -f "$f" ] || continue
        name=$("$git" config --file "$f" --get user.name || true)
        email=$("$git" config --file "$f" --get user.email || true)
        if { [ -n "$name" ] && [ "$name" != "$want_name" ]; } \
          || { [ -n "$email" ] && [ "$email" != "$want_email" ]; }; then
          echo "WARNING: $f overrides git identity ($name <$email>); remove its [user] lines"
        fi
      done
    ) || true
  '';

  home.packages = with pkgs; [
    diff2html-cli # HTML diff viewer - opens diffs in browser like a PR
    difftastic # Structural diff tool - used as git's external diff
  ];

  programs.git = {
    enable = true;
    # `git lfs install` can't write home-manager's config.
    lfs.enable = true;

    # Globally ignored paths -> written to ~/.config/git/ignore on rebuild.
    # NOTE: enabling this makes home-manager OWN that file, replacing any
    # hand-edited version, so keep this list authoritative.
    ignores = [
      ".claude/" # ignore Claude Code's per-repo dir (handoffs, settings, etc.) everywhere

      # Personal local-only artifacts — never tracked in any repo. Two forms:
      # Suffix form, for files that must sit next to tracked code (relative imports):
      "*.local.ts"
      "*.local.js"
      "*.local.mjs"
      "*.local.py"
      "*.local.ipynb"
      "*.local.sql"
      # Folder form, a natural home for standalone scripts / Marimo notebooks:
      "local/"
      "scratch/"
      ".scratch/" # wayfinder local tracker, never committed
    ];

    signing = {
      format = "openpgp";
    };

    settings = {
      user = {
        name = vars.user.fullName;
        inherit (vars.user) email;
      };

      # Use difftastic for all diffs
      diff.external = "difft";

      alias = {
        # Quick shortcuts
        st = "status";
        co = "checkout";
        br = "branch";
        ci = "commit";

        # Useful commands
        cleanup = "!git branch --merged | grep -v '\\*\\|master\\|main\\|develop' | xargs -n 1 -r git branch -d";
        unstage = "reset HEAD --";
        last = "log -1 HEAD";

        # Pretty log views
        lg = "log --graph --pretty=format:'%Cred%h%Creset -%C(yellow)%d%Creset %s %Cgreen(%cr) %C(bold blue)<%an>%Creset' --abbrev-commit --date=relative";
        lga = "log --graph --pretty=format:'%Cred%h%Creset -%C(yellow)%d%Creset %s %Cgreen(%cr) %C(bold blue)<%an>%Creset' --abbrev-commit --date=relative --all";

        # Repository root
        root = "rev-parse --show-toplevel";

        # Difftastic-powered log and show
        dlog = "log --ext-diff -p";
        dshow = "show --ext-diff";
      };
    };
  };

  # Delta: Syntax-highlighting diff viewer
  # Automatically integrates with git diff, show, and log commands
  programs.delta = {
    enable = true;

    # Auto-configure git to use delta as pager
    enableGitIntegration = true;

    options = {
      line-numbers = true; # Show line numbers in diffs
      navigate = true; # Use n/N to jump between files
      side-by-side = false; # Unified diff (change to true for split view)
      dark = true; # Dark mode color scheme
      syntax-theme = "Nord"; # Syntax highlighting theme
      keep-plus-minus-markers = true; # Keep +/- markers visible
    };
  };
}
