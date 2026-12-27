{
  config,
  inputs,
  lib,
  pkgs,
  vars,
  ...
}: {
  imports = [
    inputs.disko.nixosModules.disko
    ./audio.nix
    ./comfyui.nix
    ./t3code-server.nix
    ./disko.nix
    ./factory-hub.nix
    ./factory-services.nix
    ./hardware-configuration.nix
    ./harder-drive.nix
    ./hyprland.nix
    ./modeless-monitor.nix
    ./llm.nix
    ./login-theme.nix
    ./mac-keys.nix
    ./rices.nix
    ./secure-boot.nix
    ./upkeep.nix
    ./x-socket.nix
    ../../../modules/common
    ../../../modules/common/backup-home.nix
    ../../../modules/common/toolbox-deploy.nix
    ../../../modules/finance.nix
  ];

  networking.hostName = "bree";

  custom.desktop.enable = true;

  # Tokyo Night, as in moria's Neovim; Noctalia themes the rest.
  custom.theme.scheme = "tokyo-night-dark";
  stylix = {
    fonts.sansSerif = lib.mkForce {
      package = pkgs.inter;
      name = "Inter";
    };
    cursor = {
      package = pkgs.bibata-cursors;
      name = "Bibata-Modern-Classic";
      size = 24;
    };
  };

  # rest-server lives in home-lab, on dungeon.
  custom.backup.home = {
    enable = true;
    repository = "rest:http://${vars.networking.hosts.dungeon.tailscale}:8500/bree/";
  };

  boot.loader = {
    systemd-boot = {
      enable = true;
      editor = false;
      # Two memory-corruption signs on 2026-12-06.
      memtest86.enable = true;
    };
    efi.canTouchEfiVariables = true;
  };

  # A live NVIDIA driver swap breaks the session until reboot.
  system.autoUpgrade = {
    operation = "boot";
    allowReboot = lib.mkForce false;
  };

  # Home-network devices reach local dev servers.
  networking.firewall.trustedInterfaces = ["enp4s0"];

  # mosh-server on PATH for non-interactive ssh; LAN is trusted already.
  programs.mosh = {
    enable = true;
    openFirewall = false;
  };
  # Roaming from the Macs over the tailnet.
  networking.firewall.interfaces.tailscale0.allowedUDPPortRanges = [
    {
      from = 60000;
      to = 61000;
    }
  ];

  networking.firewall.interfaces.tailscale0.allowedUDPPorts = [28741];

  # 5900: wayvnc for macOS Screen Sharing; LAN is trusted already.
  # 3307: the factory's Dolt server; 3128: its egress proxy.
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [5900 3307 3128];

  # The factory sends workers moria's /Users paths.
  systemd.tmpfiles.rules = ["L /Users - - - - /home"];

  # Compressed RAM swap: headroom when a 35 GB model shares RAM with a game.
  zramSwap.enable = true;

  # Dedupe the store; the OS disk also holds games and models.
  nix.optimise.automatic = true;

  # CUDA builds (llama.cpp, Sunshine) aren't on cache.nixos.org.
  # Key from https://wiki.nixos.org/wiki/CUDA.
  nix.settings = {
    extra-substituters = ["https://cache.nixos-cuda.org"];
    extra-trusted-public-keys = ["cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M="];
  };

  # Always on: Sunshine and the factory need it awake.
  systemd.sleep.settings.Sleep = {
    AllowSuspend = "no";
    AllowHibernation = "no";
    AllowHybridSleep = "no";
    AllowSuspendThenHibernate = "no";
  };

  hardware = {
    graphics = {
      enable = true;
      enable32Bit = true;
      extraPackages = [pkgs.nvidia-vaapi-driver];
    };
    nvidia = {
      # Newest non-beta branch, not the older production one.
      package = config.boot.kernelPackages.nvidiaPackages.latest;
      open = true;
      modesetting.enable = true;
      powerManagement.enable = true;
      # Keeps the GPU initialised for the headless llama-cpp service.
      nvidiaPersistenced = true;
    };
    nvidia-container-toolkit.enable = true;
    bluetooth = {
      enable = true;
      powerOnBoot = true;
      settings.General.Experimental = true;
    };
    # Xbox pads over Bluetooth.
    xpadneo.enable = true;
  };
  services.xserver.videoDrivers = ["nvidia"];

  nixpkgs.overlays = [
    # Electron 43 on NVIDIA Wayland draws stale frames.
    # x11: Wayland Obsidian reads no clipper clipboard.
    (_: prev: {
      obsidian = prev.obsidian.override {commandLineArgs = "--disable-gpu-compositing --ozone-platform=x11";};
    })
    # TEMPORARY: KDE 528824; delete at kwin 6.8.4.
    (_: prev: {
      kdePackages =
        if prev.lib.versionOlder prev.kdePackages.kwin.version "6.8.4"
        then
          prev.kdePackages.overrideScope (_: kprev: {
            kwin = kprev.kwin.overrideAttrs (old: {
              patches =
                (old.patches or [])
                ++ [
                  (prev.fetchurl {
                    url = "https://invent.kde.org/plasma/kwin/-/commit/19404161bc367b87b794361915b85a14c034ec63.patch";
                    hash = "sha256-ZXyQvo8gUfdCpYPkzjg4jVAuyvDkAvKwF0POs1iDb2g=";
                  })
                ];
            });
          })
        else prev.kdePackages;
    })
    # TEMPORARY (2026-12-06): Discord from nixpkgs master, not nixos-unstable.
    # Bug: Discord 1.0.171 dies at launch with "A fatal JavaScript error
    # occurred: Cannot find module 'discord_desktop_core'" after Discord changed
    # its updater (nixpkgs issues #587050, #597546).
    # Fix: nixpkgs PR #596428, merged to master 2026-12-02 (commit 7bdf9f80).
    # Remove this overlay once nixos-unstable contains that commit:
    #   gh api repos/NixOS/nixpkgs/compare/7bdf9f80aae7d213a657a1ff4601c12a9c57a143...nixos-unstable -q .status
    # prints "ahead" or "identical" when it does (and "behind" while it doesn't).
    # Then delete this block, deploy, and check Discord starts on bree.
    (_: prev: {
      inherit (import inputs.nixpkgs-llama {
        inherit (prev.stdenv.hostPlatform) system;
        config.allowUnfree = true;
      }) discord;
    })
  ];

  # VA-API on NVIDIA needs the direct backend.
  environment.sessionVariables = {
    LIBVA_DRIVER_NAME = "nvidia";
    NVD_BACKEND = "direct";
    # nvidia-vaapi-driver needs it in Firefox.
    MOZ_DISABLE_RDD_SANDBOX = "1";
    NIXOS_OZONE_WL = "1";
  };
  boot.kernelParams = ["nvidia.NVreg_TemporaryFilePath=/var/tmp"];
  # Proton-GE uses /dev/ntsync for cheaper sync.
  boot.kernelModules = ["ntsync"];

  # Bound to the session; no ordering cycle.
  systemd.user.services.sunshine = let
    sessions = ["plasma-workspace-wayland.target" "hyprland-session.target"];
    conf = (pkgs.formats.keyValue {}).generate "sunshine.conf" config.services.sunshine.settings;
  in {
    wantedBy = sessions;
    partOf = sessions;
    # kwin capture only works under KWin.
    serviceConfig.ExecStart = lib.mkForce (pkgs.writeShellScript "sunshine-start" ''
      capture=kwin
      ${pkgs.systemd}/bin/systemctl --user show-environment | ${pkgs.gnugrep}/bin/grep -qx XDG_CURRENT_DESKTOP=Hyprland && capture=wlr
      exec ${config.services.sunshine.package}/bin/sunshine ${conf} capture=$capture
    '');
    # Relogin starts it before the compositor is up.
    serviceConfig.ExecStartPre = pkgs.writeShellScript "wait-for-kwin" ''
      for _ in {1..60}; do
        d=$(${pkgs.systemd}/bin/systemctl --user show-environment | ${pkgs.gnused}/bin/sed -n 's/^WAYLAND_DISPLAY=//p')
        [ -n "$d" ] && [ -S "$XDG_RUNTIME_DIR/$d" ] && exit 0
        ${pkgs.coreutils}/bin/sleep 1
      done
      exit 1
    '';
  };

  programs = {
    steam = {
      enable = true;
      remotePlay.openFirewall = true;
      extest.enable = true;
      extraCompatPackages = [pkgs.proton-ge-bin];
      gamescopeSession.enable = true;
      package = pkgs.steam.override {extraEnv.MANGOHUD = true;};
    };
    gamemode.enable = true;
    gamescope.enable = true;
    gpu-screen-recorder.enable = true;
  };

  services = {
    scx-loader = {
      enable = true;
      config.default_sched = "scx_lavd";
    };
    openssh.enable = true;
    # Resolve .local names, e.g. steamdeck.local.
    avahi.nssmdns4 = true;

    sunshine = {
      enable = true;
      autoStart = true;
      openFirewall = true;
      capSysAdmin = false;
      package = pkgs.sunshine.override {cudaSupport = true;};
      settings = {
        encoder = "nvenc";
        # Unset, kwingrab takes an arbitrary monitor.
        output_name = "DP-1";
      };
    };

    # Sunshine cannot stream a locked screen.
    displayManager.autoLogin = {
      enable = true;
      user = vars.user.name;
    };

    lact.enable = true;
    udev.packages = [pkgs.streamcontroller pkgs.headsetcontrol];
  };

  users.users.${vars.user.name}.extraGroups = ["uinput" "i2c"];

  # DDC/CI for Noctalia's external-monitor brightness.
  hardware.i2c.enable = true;

  environment.systemPackages = with pkgs; [
    ddcutil
    libva-utils
    headsetcontrol
    mangohud
    streamcontroller
    nvtop
    nix-tree
    duf
    gping
    trippy # raw sockets: run `sudo trip`
    kdePackages.qtstyleplugin-kvantum
    qpwgraph
    pavucontrol
    gpu-screen-recorder-gtk
    # ~3.5 GB closure: bundles the whole agent.
    inputs.hermes-agent.packages.${pkgs.stdenv.hostPlatform.system}.desktop
  ];

  home-manager = {
    sharedModules = [inputs.plasma-manager.homeModules.plasma-manager];
    users.${vars.user.name} = {
      imports = [./home.nix ../../../modules/home/factory-worker.nix];
      custom.programs.pi.machine = "bree";
    };
  };
}
