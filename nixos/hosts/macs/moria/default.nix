{
  lib,
  pkgs,
  vars,
  ...
}: let
  # dungeon's Syncthing device ID, from its UI after the first start. Empty
  # declares nothing, so a rebuild before then is harmless.
  dungeonSyncthingId = "X7KUTM4-4HZTCXP-RTPHNEK-IWTWWUI-IUVUSWS-R3FVLIF-EKNWT43-IIRR5QQ";
in {
  imports = [
    ../../../modules/darwin/common.nix
    ../../../modules/darwin/homebrew-server.nix
    ../../../modules/darwin/home.nix
    ../../../modules/darwin/omlx.nix
    # Never citadel: personal finance stays off the work laptop.
    ../../../modules/finance.nix
    # Raise the Metal wired-memory ceiling. macOS defaults the GPU to 75% of
    # unified memory (96 GB here) while oMLX's own auto ceiling is ~84% —
    # measured 86-87 GB steady with the builder and orchestrator models both
    # resident, so nine gigabytes from a wall oMLX cannot see.
    ../../../modules/darwin/gpu-wired-limit.nix
    ../../../modules/darwin/awake-on-ac.nix
    # FluidVoice: Caps Lock dictates; Shift/Option pick Command/Write Mode.
    ../../../modules/darwin/fluidvoice.nix
    # PI WEB — supervise pi sessions from a browser. moria only: it is the
    # 128GB box and already runs oMLX, so sessions and inference stay together.
    ../../../modules/darwin/pi-web.nix
    ../../../modules/darwin/hermes-desktop.nix
    # ComfyUI — image generation on this GPU, behind comfy.grehg2.xyz.
    ../../../modules/darwin/comfyui.nix
    # Strata — the heavy local model, Qwen3.8-Flash-Next, on :8080.
    ../../../modules/darwin/strata.nix
  ];

  networking.hostName = "moria";

  # moria builds for every Mac.
  custom.nixCache.push = true;

  # Hermes' key: reel transcription only.
  users.users.${vars.user.name}.openssh.authorizedKeys.keys = [
    "restrict,command=\"/Users/${vars.user.name}/${vars.paths.toolbox}/bin/instagram-transcribe-moria.sh\" ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFMxwdR8UdqWn3YD0kBX5yREKgQCF0kq/1ItiyKV083V hermes-moria-transcribe"
  ];

  # Display sleep timeout (30 minutes instead of default 5)
  power.sleep.display = lib.mkForce 30;

  # Moria-only casks, kept out of the shared homebrew-server.nix so the headless
  # dungeon server doesn't pull them in. nix-darwin merges these into the
  # casks list from modules/darwin/homebrew-server.nix.
  #   crossover — run Windows keyboard/mouse games natively (Wine + GPTK).
  #               Whisky is discontinued (Apr 2025); CrossOver is the path.
  #   moonlight — stream games in (from the Steam Deck via Sunshine, or from
  #               the desktop over Tailscale). Native Apple-Silicon Metal client.
  #   telegram  — the native macOS client, not the Qt `telegram-desktop`.
  #   anki      — flashcards; bin/anki/ scripts read its collection.
  #   blender   — loser-picks model cleanup scripts (bpy, headless).
  # Note: the gaming apps' state (CrossOver bottles, Moonlight host pairing) is
  # runtime config, not declarative — same as oMLX model downloads.
  homebrew.casks = [
    "crossover"
    "moonlight"
    "telegram"
    "anki"
    "blender"
    "jordanbaird-ice"
    "stats"
    "localsend"
  ];

  home-manager.users.${vars.user.name} = {
    # Moria-specific packages: whisper for local transcription, ffmpeg to extract
    # audio from video first. The comment here used to also claim a Python for
    # parakeet-mlx — that was for bin/audio-transcript.py, which now lives in
    # roger (roger/audio/transcribe.py) and brings its own environment.
    home.packages = with pkgs; [
      whisper-ctranslate2
      ffmpeg
      nix-tree
      lazydocker
      duf
    ];

    # Feeds paperless's inbox on dungeon (home-lab docs/syncthing.md). Tailscale
    # only: discovery, relays and NAT traversal stay off.
    services.syncthing = lib.mkIf (dungeonSyncthingId != "") {
      enable = true;
      overrideDevices = true;
      overrideFolders = true;
      settings = {
        options = {
          globalAnnounceEnabled = false;
          localAnnounceEnabled = false;
          relaysEnabled = false;
          natEnabled = false;
          urAccepted = -1;
        };
        devices.dungeon = {
          id = dungeonSyncthingId;
          # LAN address at home, Tailscale away.
          addresses = ["tcp://syncthing.grehg2.xyz:22000"];
        };
        folders.paperless-inbox = {
          id = "paperless-inbox";
          path = "/Users/${vars.user.name}/PaperlessInbox";
          devices = ["dungeon"];
          type = "sendreceive";
          ignorePerms = true;
          versioning = null;
        };
      };
    };
  };

  # Deploy oMLX with moria-specific settings (32GB hot cache for M4 Max 128GB).
  # The symlink + jq-merge + restart logic lives in modules/darwin/omlx.nix.
  services.omlxDeploy = {
    enable = true;
    cacheSize = "32GB";
    # Idle models hold memory Strata's mmap'd weights need.
    idleTimeoutSeconds = 1800;
  };

  services.fluidvoice.enable = true;

  services.hermesDesktop.enable = true;

  # Keep pi's Reddit session cookie current by copying it out of Firefox.
  #
  # Reddit expires it every few days and offers no refresh-token flow, so this
  # cannot renew a session — only copy one you already have. It no-ops while the
  # existing cookie still authenticates, and notifies if Firefox cannot supply a
  # working one. See bin/reddit-cookie-sync.sh for the full tradeoff.
  #
  # A user agent, not postActivation: it needs the network and the user's own
  # Firefox profile, neither of which root-at-activation should be touching.
  launchd.user.agents.reddit-cookie-sync = {
    serviceConfig = {
      ProgramArguments = [
        "/bin/bash"
        "/Users/${vars.user.name}/${vars.paths.toolbox}/bin/reddit-cookie-sync.sh"
      ];
      RunAtLoad = true;
      StartInterval = 86400; # daily; the cookie lasts a few days
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/reddit-cookie-sync.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/reddit-cookie-sync.log";
    };
  };

  # Nightly pi regression suite; alerts only on repeat or mass failures.
  # A missed 03:30 (asleep) runs on wake. moria only: it hosts the model.
  launchd.user.agents.pi-eval-nightly = {
    serviceConfig = {
      ProgramArguments = [
        "/Users/${vars.user.name}/${vars.paths.toolbox}/bin/pi-eval-nightly.py"
      ];
      EnvironmentVariables.PATH = "/etc/profiles/per-user/${vars.user.name}/bin:/Users/${vars.user.name}/.nix-profile/bin:/opt/homebrew/bin:/usr/bin:/bin";
      StartCalendarInterval = [
        {
          Hour = 3;
          Minute = 30;
        }
      ];
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/pi-eval-nightly.launchd.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/pi-eval-nightly.launchd.log";
    };
  };

  # PI WEB deploys its config here; the service itself is installed once with
  # `just pi-web-setup`. See modules/darwin/pi-web.nix for why nix does not own
  # its launchd agents.
  custom.programs.piWeb.enable = true;

  # Installed once with `just comfyui-setup`. Why: docs/image-models.md.
  custom.services.comfyui.enable = true;

  # The heavy model, beside oMLX's light one. Installed once with
  # `just strata-setup`. Why: docs/model-evaluation.md.
  custom.services.strata.enable = true;

  # 128 GB box serving two models at once. macOS would cap the GPU at 96 GB
  # (its 75% default) while oMLX budgets against ~107 GB, so the kernel wall is
  # one oMLX cannot see. 16 GB back is generous because this host also runs the
  # Hermes desktop app, a browser and terminals.
  custom.system.gpuWiredLimit = {
    enable = true;
    reserveGb = 16;
  };

  # Orchestrators run here overnight, often lid closed: `awake.sh on` first.
  custom.system.awakeOnAc.enable = true;
}
