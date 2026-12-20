# Shared package lists for the NixOS + nix-darwin system configs and both
# home-manager profiles, so the baseline lives in one place.
#
# This is a plain function (NOT a NixOS/nix-darwin module) because the two
# module systems differ; each caller imports it with its own `pkgs`:
#
#   let basePackages = import ../../config/base-packages.nix pkgs;
#   in { environment.systemPackages = basePackages.systemPackages ++ [...]; }
pkgs: {
  # CLI tools installed system-wide on every host (NixOS and Darwin).
  systemPackages = with pkgs; [
    bat
    zsh
    file
    git
    git-lfs # loser-picks art binaries
    htop
    jq
    rsync
    tldr
    neovim
    unzip
    wget
    curl
    openssl # `openssl rand` in secret-creating commands
    zip
    tree
    ncdu
    dust # disk usage as a bar-chart tree
    gdu # fast interactive ncdu-style browser
    gcc
    lazygit
    ripgrep
    fd
    gnumake
    docker-compose

    # Modern CLI tools
    direnv # kept in nix for nix-direnv caching (see tui/direnv)
    btop
    bruno-cli
    yq-go
    hyfetch # neofetch left nixpkgs; ships its fork `neowofetch`
    t3code # `t3` server the phone app drives
  ];

  # User (home-manager) packages shared by the NixOS and Darwin profiles.
  # A few tools (git, ripgrep, ncdu) intentionally appear here AND in
  # systemPackages: system-wide for root/services, and in the user profile.
  homePackages = with pkgs; [
    ncdu
    ripgrep
    hugo
    go
    duckdb
    yt-dlp
    ffmpeg # yt-dlp needs it to merge best-quality video+audio streams
    uv
    hyperfine
    watchexec
    glow
    xh
    jless
    dprint # pi workers format with it
    firefox-sync-client # ffsclient; notes-triage-fetch.py --tabs
    # Filters shell output before it reaches Claude Code (`rtk hook claude` in
    # claude/settings.json) and pi (dot/pi/.pi/agent/extensions/rtk.ts).
    # Both fail open when the binary is missing, which is how NixOS hosts ran
    # without it for months. moria's hand-installed Homebrew copy shadows this
    # one because /opt/homebrew/bin sorts first on PATH; that is fine.
    rtk
    git
    (python3.withPackages (ps:
      with ps; [
        youtube-transcript-api
      ]))
  ];
}
