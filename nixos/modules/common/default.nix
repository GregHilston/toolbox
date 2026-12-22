{
  config,
  lib,
  pkgs,
  vars,
  ...
}: let
  basePackages = import ../../config/base-packages.nix pkgs;
in {
  imports = [
    ./core.nix
    ./desktop.nix
    ./keyd.nix
    ./t3code-policy.nix
    ../codex.nix
    ../../modules/stylix
  ];

  nix.settings = {
    # llm-agents.nix builds (claude-code).
    extra-substituters = ["https://cache.numtide.com"];
    extra-trusted-public-keys = ["niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="];
  };

  # nix-index's hook replaces this one.
  programs.command-not-found.enable = false;

  # Without `flake`, nixos-upgrade rebuilds from channels.
  system.autoUpgrade = {
    enable = true;
    allowReboot = true;
    flake = "github:GregHilston/toolbox?dir=nixos#${config.networking.hostName}";
    randomizedDelaySec = "45min";
  };

  # useGlobalPkgs/useUserPackages/backupFileExtension/extraSpecialArgs come from
  # the shared homeManagerModule in flake-modules/hosts.nix.
  home-manager.users.${vars.user.name} = import ../../modules/home;

  # nixpkgs overlays + allowUnfree come from the shared nixpkgsModule in
  # flake-modules/hosts.nix. nix settings, networking, locale, and the base
  # user (groups networkmanager + wheel) come from ./core.nix.

  # No sshd settings here on purpose. The hosts that run sshd (mines, home-lab)
  # take the nixpkgs defaults; a wrapper module used to spell out
  # ports/PasswordAuthentication/X11Forwarding/PermitRootLogin, all of which
  # already matched the default, plus UseDns = true, which was removed because
  # nothing in this repo can use it (no `from=` restrictions in
  # authorizedKeys, no `Match host`, no AllowUsers/DenyUsers) while it makes
  # sshd reverse-resolve every connecting client — through, on mines, the same
  # VMware NAT DNS proxy this repo already works around elsewhere.

  # Headless hosts skip the NixOS manual build.
  documentation.nixos.enable = lib.mkDefault config.custom.desktop.enable;

  # Idle IO would stall desktop builds.
  nix.daemonIOSchedClass = lib.mkIf (!config.custom.desktop.enable) "idle";
  nix.daemonIOSchedPriority = lib.mkIf (!config.custom.desktop.enable) 7;

  # Allows using nix-ld to run dynamically linked ELF binaries
  # from Nix store without needing to build a fully static binary.
  # For example, this will allow VSCode server to run properly.
  programs.nix-ld.enable = true;

  # Virtualisation — Docker only (no libvirt/podman)
  virtualisation = {
    libvirtd.enable = false;
    docker.enable = true;
    podman.enable = false;
  };
  programs = {
    virt-manager.enable = false;

    # 1Password system integration (CLI + browser extension support).
    # Browser integration automatically works for Firefox, Chrome, and Brave.
    # The 1Password GUI lives in ./desktop.nix (gated on custom.desktop.enable).
    _1password.enable = true;
  };

  # The KDE Plasma desktop stack (xserver/sddm/plasma6/pipewire/rtkit/1Password
  # GUI) lives in ./desktop.nix, gated on custom.desktop.enable.

  # Top up the base user (defined in ./core.nix) with desktop/docker groups.
  users.users.${vars.user.name}.extraGroups =
    ["input" "docker"]
    # gamemode's polkit rule only trusts this group.
    ++ lib.optional config.programs.gamemode.enable "gamemode";

  environment = {
    # Shared baseline (config/base-packages.nix) plus NixOS-only extras.
    # Darwin gets just/stow/gh/ngrok via Homebrew, so they live here, not in
    # the base. Note: xclip lives in home.packages behind the desktop
    # conditional so GUI systems get a clipboard while WSL doesn't.
    systemPackages =
      basePackages.systemPackages
      ++ (with pkgs; [
        tmux
        fastfetch
        just
        stow
        python3
        pandoc
        gh
        herdr
        # Its codex would shadow modules/codex.nix's.
        (t3code.override {enableCodex = false;})
        ngrok # nix stand-in for the macOS `ngrok` Homebrew cask
      ]);

    sessionVariables = {
      EDITOR = "nvim";
    };

    variables = {
      # Nix Python can't load wheels' libstdc++.
      UV_PYTHON_PREFERENCE = "only-managed";
      # uv's standalone Python misses NixOS's CA bundle.
      SSL_CERT_FILE = "/etc/ssl/certs/ca-certificates.crt";
    };
  };

  system.stateVersion = "24.05";
}
