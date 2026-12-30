{
  pkgs,
  vars,
  lib,
  ...
}: let
  # NFS mounts on macOS: nix-darwin has no `fileSystems` support, so each share is a
  # launchd daemon that waits for the server to answer ping, then mounts NFSv3.
  # KeepAlive(SuccessfulExit=false) + the "already mounted? exit 0" guard means it
  # remounts after a network drop without thrashing. This helper holds the shared
  # retry/ping/mount logic; only the per-share fields below differ.
  mkNfsMountDaemon = {
    mountPoint,
    server,
    path,
    retries,
    logFile,
  }: {
    script = ''
      MOUNT_POINT="${mountPoint}"
      NFS_SERVER="${server}"
      NFS_PATH="${path}"

      # Create mount point if it doesn't exist
      /bin/mkdir -p "$MOUNT_POINT"

      # If already mounted, nothing to do
      if /sbin/mount | /usr/bin/grep -q "$MOUNT_POINT"; then
        exit 0
      fi

      # Wait for the NFS server to be reachable (${toString retries} tries × 5s)
      for i in $(seq 1 ${toString retries}); do
        if /sbin/ping -c 1 -W 1 "$NFS_SERVER" >/dev/null 2>&1; then
          break
        fi
        /bin/sleep 5
      done

      # Mount the NFS share. Flags (macOS NFSv3):
      #   resvport  privileged source port (required on macOS)
      #   vers=3    macOS defaults to v4, which hangs against these servers
      #   nolock    servers don't run rpc.statd; consistency handled elsewhere
      #   soft,intr return/interrupt on timeout instead of hanging indefinitely
      #   rw        read-write (Docker bind mounts / backup writes)
      /sbin/mount -t nfs -o resvport,vers=3,nolock,soft,intr,rw "$NFS_SERVER:$NFS_PATH" "$MOUNT_POINT"
    '';
    serviceConfig = {
      RunAtLoad = true;
      # Retry every 30s if the mount fails (e.g., server not yet up after reboot)
      KeepAlive = {
        SuccessfulExit = false;
      };
      ThrottleInterval = 30;
      StandardOutPath = logFile;
      StandardErrorPath = logFile;
    };
  };

  # Daily check for a newly published issue of a magazine: build its epub, validate it
  # (epubcheck), import it into the calibre container with a kepub conversion, and
  # Pushover-notify. Idempotent — state.json in each script's own directory means a day
  # with nothing new is a fast, silent no-op, so RunAtLoad/KeepAlive don't matter here the
  # way they do for the open-a agents below. Source lives in home-lab, not here; see
  # home-lab/scripts/periodicals/README.md for the pipeline and its gotchas.
  mkPeriodicalAgent = name: hour: {
    serviceConfig = {
      ProgramArguments = [
        "/bin/bash"
        "/Users/${vars.user.name}/${vars.paths.homeLab}/scripts/periodicals/${name}/run.sh"
      ];
      RunAtLoad = false;
      StartCalendarInterval = [
        {
          Hour = hour;
          Minute = 0;
        }
      ];
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/${name}-run.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/${name}-run.log";
    };
  };

  # A job from home-lab/scripts, never run on deploy.
  mkScriptAgent = name: command: schedule: {
    serviceConfig =
      {
        ProgramArguments =
          [
            "/bin/bash"
            "/Users/${vars.user.name}/${vars.paths.homeLab}/scripts/${builtins.head command}"
          ]
          ++ builtins.tail command;
        RunAtLoad = false;
        StandardOutPath = "/Users/${vars.user.name}/Library/Logs/${name}.log";
        StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/${name}.log";
      }
      // schedule;
  };

  # A Claude Remote Control server for one ~/Git repo, so the Claude app can
  # start sessions in it (toolbox bin/claude-rc.sh). KeepAlive because the
  # server exits when it has been offline for a while.
  mkClaudeRcAgent = repo: {
    serviceConfig = {
      ProgramArguments = [
        "/bin/bash"
        "/Users/${vars.user.name}/${vars.paths.toolbox}/bin/claude-rc.sh"
        repo
      ];
      RunAtLoad = true;
      KeepAlive = true;
      ThrottleInterval = 30;
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/claude-rc-${repo}.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/claude-rc-${repo}.log";
    };
  };
in {
  imports = [
    ../../../modules/darwin/common.nix
    ../../../modules/darwin/homebrew-server.nix
    ../../../modules/darwin/home.nix
    ../../../modules/darwin/camera-vlm.nix
    ../../../modules/darwin/omlx.nix
    ../../../modules/darwin/t3code-server.nix
    # Never citadel: personal finance stays off the work laptop.
    ../../../modules/finance.nix
  ];

  networking.hostName = "dungeon";

  # Upgrades under running services break them.
  homebrew.onActivation.upgrade = lib.mkForce false;
  system.defaults.CustomUserPreferences."dev.kdrag0n.MacVirt".SUAutomaticallyUpdate = false;

  # Enable SSH (Remote Login) for remote access
  services.openssh.enable = true;

  # moria's factory key: rsync into ~/factory-media only, no shell.
  users.users.${vars.user.name}.openssh.authorizedKeys.keys = [
    "restrict,command=\"${pkgs.rrsync}/bin/rrsync /Users/${vars.user.name}/factory-media\" ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIeaDzOqVyzEA57ta81HLneZdUoOEWTAGI997x6Uiigl factory-media"
  ];

  # Server mode — prevent sleep when lid is closed (clamshell mode)
  #
  # PROBLEM:
  # This MacBook Pro (Apple Silicon M4 Pro) runs as a headless Docker server via
  # OrbStack with the lid closed 99% of the time. By default, macOS enters
  # "Clamshell Sleep" the moment the lid closes unless an external display is
  # attached. When the machine sleeps, OrbStack's Linux VM suspends, the Docker
  # socket becomes unresponsive (`docker ps` hangs), NFS mounts go stale, and
  # all containers go offline.
  #
  # WHY caffeinate AND power.sleep.* ARE NOT ENOUGH:
  # - `caffeinate -sdi` prevents idle/display/system sleep via software assertions,
  #   but macOS on Apple Silicon ignores ALL software sleep assertions for the
  #   hardware-level clamshell sleep event. pmset logs confirm:
  #     "Entering Sleep state due to 'Clamshell Sleep'"
  #   even with caffeinate running and power.sleep set to "never".
  # - `pmset standby 0 / hibernatemode 0` disable secondary sleep mechanisms but
  #   do not prevent the initial clamshell sleep trigger.
  #
  # THE FIX — `pmset -a disablesleep 1`:
  # This is an undocumented pmset flag that completely disables ALL sleep,
  # including clamshell sleep on Apple Silicon. It shows up in `pmset -g` as
  # `SleepDisabled 1`. This is set in the activation script below.
  #
  # We keep three layers of defense for robustness:
  #   1. power.sleep.* — nix-darwin's declarative pmset wrappers (idle sleep only)
  #   2. pmset -a disablesleep 1 — the critical fix for clamshell sleep (activation script)
  #   3. caffeinate daemon — belt-and-suspenders for idle sleep assertions
  #
  # If the machine still sleeps, a hardware HDMI dummy plug (~$8) is the nuclear
  # option — it fakes an external display so macOS enters normal clamshell mode.
  #
  # References:
  #   https://github.com/Moarram/wake (script built around disablesleep)
  #   https://www.macworld.com/article/673295/how-to-use-macbook-with-lid-closed-stop-closed-mac-sleeping.html
  #   https://github.com/waydabber/BetterDisplay (software dummy display alternative)
  #
  # WARNING: Reduced cooling with lid closed — ensure adequate ventilation.
  power.sleep.computer = "never";
  power.sleep.display = lib.mkForce "never";

  # caffeinate daemon — continuously asserts against idle/display/system sleep.
  # NOTE: This alone does NOT prevent clamshell sleep on Apple Silicon (see above).
  # Kept as a secondary measure alongside the pmset disablesleep override.
  # Must be plugged into a power source to stay awake with lid closed.
  #
  # Flags:
  #   -s  prevent system (idle) sleep while on AC power
  #   -d  prevent display sleep
  #   -i  prevent idle sleep regardless of power source
  launchd.daemons.prevent-sleep = {
    command = "/usr/bin/caffeinate -sdi";
    serviceConfig = {
      KeepAlive = true;
      RunAtLoad = true;
    };
  };

  # NFS mount for Unraid data share (NFSv3 over LAN). Used by Docker container bind
  # mounts; mirrors the NixOS VM mount at hosts/vms/home-lab/default.nix and matches
  # SERVER_DATA_SHARE_MOUNT_POINT in the home-lab .env.
  launchd.daemons.mount-unraid-data = mkNfsMountDaemon {
    mountPoint = "/Volumes/unraid-data";
    server = vars.networking.hosts.unraid.lan;
    path = "/mnt/user/data";
    retries = 12; # ~60s — LAN server, usually up quickly
    logFile = "/var/log/mount-unraid-data.log";
  };

  # NFS mount for Fob offsite backup (Raspberry Pi over Tailscale). Used by Kopia for
  # offsite backups, not by Docker. Tailscale may be slow to connect at boot, so wait longer.
  launchd.daemons.mount-fob-backup = mkNfsMountDaemon {
    mountPoint = "/Volumes/fob-backup";
    server = vars.networking.hosts.fob.tailscale;
    path = "/mnt/mothership";
    retries = 24; # ~120s — Tailscale may take time to come up
    logFile = "/var/log/mount-fob-backup.log";
  };

  # Healthchecks.io ping — signals that dungeon is alive and has network.
  # If this stops, healthchecks.io sends an alert (power outage, network down, etc.)
  launchd.daemons.healthcheck-ping = {
    serviceConfig = {
      # The ping URL is a secret: `just secrets`.
      ProgramArguments = [
        "/bin/sh"
        "-c"
        ''url=$(sed -n 's/^HEALTHCHECK_PING_URL=//p' /Users/${vars.user.name}/${vars.paths.toolbox}/nixos/secrets/.env) && exec /usr/bin/curl -fsS --retry 3 "$url"''
      ];
      StartInterval = vars.services.healthchecks.intervalSeconds;
      StandardOutPath = "/var/log/healthcheck-ping.log";
      StandardErrorPath = "/var/log/healthcheck-ping.log";
    };
  };

  # OrbStack forgets USB attaches on restart; re-attach.
  # User agent: it needs the OrbStack docker context.
  launchd.user.agents.orb-usb-attach = {
    serviceConfig = {
      ProgramArguments = [
        "/bin/bash"
        "/Users/${vars.user.name}/${vars.paths.homeLab}/scripts/orb-usb-attach.sh"
      ];
      RunAtLoad = true;
      StartInterval = 60;
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/orb-usb-attach.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/orb-usb-attach.log";
    };
  };

  # Detect & auto-heal stale NFS file handles (ESTALE) on the home-lab_nfs-* Docker volumes.
  # Runs as a USER agent (not a system daemon) so it inherits the GUI/OrbStack docker context.
  # Root cause + manual fix: home-lab/CLAUDE.md → "NFS Stale File Handle (ESTALE)".
  launchd.user.agents.nfs-stale-check = {
    serviceConfig = {
      ProgramArguments = [
        "/bin/bash"
        "/Users/${vars.user.name}/${vars.paths.homeLab}/scripts/nfs-stale-check.sh"
      ];
      RunAtLoad = true;
      StartInterval = 300; # every 5 min — probe is cheap (a few `docker exec ls`)
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/nfs-stale-check.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/nfs-stale-check.log";
    };
  };

  # Detect mains power loss/restoration, alert via Pushover, and Wake-on-LAN Unraid back
  # up once power returns. Detection works by probing the PoE cameras, which are
  # deliberately NOT on battery backup — so their reachability IS the mains signal.
  # Deliberately a plain launchd agent rather than a Grafana rule: Grafana and Prometheus
  # are containers inside OrbStack, exactly the stack most likely to be degraded during a
  # power event. This depends on nothing but the network.
  # Full topology + signal ladder: home-lab/docs/power-outage.md.
  launchd.user.agents.power-watch = {
    serviceConfig = {
      ProgramArguments = [
        "/bin/bash"
        "/Users/${vars.user.name}/${vars.paths.homeLab}/scripts/power-watch.sh"
      ];
      RunAtLoad = true;
      # Every 60s. Far tighter than nfs-stale-check's 5 min because the whole point is to
      # catch the outage while there is still battery left to act on; the probe is two TCP
      # connects. A 2-run confirm streak means an edge is declared ~2 min after the event.
      StartInterval = 60;
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/power-watch.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/power-watch.log";
    };
  };

  # Detect drift between ProtonVPN's forwarded port and Transmission's peer-port, and
  # re-run the sync that should have run on its own.
  #
  # gluetun's up-command pages when it RUNS AND FAILS. It cannot cover the up-command not
  # running at all — nothing failed, so nothing alerts, while Transmission listens on a port
  # Proton no longer forwards and receives no inbound peers. Confirmed 2026-08-13: a gluetun
  # restart stranded the netns members, the sync failed against an unreachable RPC, and
  # Proton then handed back THE SAME PORT — so the up-command never fired again and the
  # staleness had nothing watching it.
  #
  # 15 min, not 5: the condition is silent-but-not-urgent (inbound peers only), the probe
  # costs two `docker exec`s, and the script itself confirms drift over 2 consecutive runs
  # before acting — so a real drift is healed within ~30 min while a reconnect's brief,
  # legitimate mismatch is never mistaken for one.
  # Rationale + failure modes: home-lab/docs/runbooks/proton-port-sync-failed.md.
  launchd.user.agents.port-sync-check = {
    serviceConfig = {
      ProgramArguments = [
        "/bin/bash"
        "/Users/${vars.user.name}/${vars.paths.homeLab}/scripts/port-sync-check.sh"
      ];
      RunAtLoad = true;
      StartInterval = 900;
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/port-sync-check.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/port-sync-check.log";
    };
  };

  # Detect Frigate's GenAI descriptions being silently down.
  #
  # This is invisible to every monitoring layer we have: object detection is unaffected
  # (yolov9-t runs on the ANE), no container restarts, no HTTP probe moves, no cAdvisor
  # metric changes. Frigate looks perfectly healthy while writing no descriptions.
  # home-lab/docs/runbooks/frigate-genai-down.md said to build this "if it recurs" — it
  # recurred on 2026-08-16, when a `brew upgrade` left oMLX running a deleted bundle and
  # every GenAI request 409'd on a cached model-load failure. It was found days later by
  # accident, reading an unrelated log.
  #
  # One real vision round-trip through oMLX; Pushover on two consecutive failures.
  # Read-only by design — it never restarts oMLX, because an auto-heal would mask exactly
  # the recurring upgrade bug it exists to surface.
  launchd.user.agents.frigate-genai-check = {
    serviceConfig = {
      ProgramArguments = [
        "/bin/bash"
        "/Users/${vars.user.name}/${vars.paths.homeLab}/scripts/frigate-genai-check.sh"
      ];
      RunAtLoad = true;
      # Every 30 min. Far looser than port-sync-check's 15 min: a missing description is
      # not urgent, and each run costs a real VLM inference that competes with Frigate's
      # own GenAI calls for the same ~28GB Metal ceiling.
      StartInterval = 1800;
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/frigate-genai-check.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/frigate-genai-check.log";
    };
  };

  # Detect Frigate's capture pipeline being FROZEN while Frigate reports itself healthy.
  #
  # Distinct from frigate-genai-check above, which watches a feature. This watches whether
  # Frigate is doing its job at all.
  #
  # Incident 2026-08-19 -> 2026-08-29: one worker thread (the inter-process dispatcher)
  # died on a JSONDecodeError. Python does not restart a crashed thread and the parent
  # never noticed. ffmpeg kept capturing into a pipe nobody read; the API kept answering
  # 200; Docker reported `healthy` throughout. TEN DAYS with no recordings and no events.
  # The footage is gone. It was found only because someone noticed the camera tiles were
  # black.
  #
  # Deliberately NOT a Grafana rule on Frigate's own metrics: /api/metrics is rendered
  # from the same in-memory stats dict that froze, so `frigate_camera_fps` read 5.0 for
  # the whole outage. A rule on it would have reported success through the failure it
  # exists to catch. This asks two questions Frigate cannot fake instead — is it still
  # writing .mp4 segments, and is any camera's image still changing between two samples.
  #
  # Read-only by design. It never restarts Frigate: the restart is the fix, but it also
  # clears the in-memory log holding the traceback, and the 2026-08-19 payload was lost
  # exactly that way.
  launchd.user.agents.frigate-recording-check = {
    serviceConfig = {
      ProgramArguments = [
        "/bin/bash"
        "/Users/${vars.user.name}/${vars.paths.homeLab}/scripts/frigate-recording-check.sh"
      ];
      RunAtLoad = true;
      # Every 15 min, matching port-sync-check. With a 30-min staleness threshold and a
      # 2-run confirmation streak that puts detection ~45 min after a freeze, against the
      # ten days it actually took. Each run is ~3s and touches only the newest two date
      # directories, so this is cheap enough to run often.
      StartInterval = 900;
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/frigate-recording-check.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/frigate-recording-check.log";
    };
  };

  # Unraid array disk health → node_exporter textfile (home-lab scripts/unraid-disk-metrics.sh).
  # Reads Unraid's own caches over SSH, never smartctl, so it cannot wake a sleeping disk.
  launchd.user.agents.unraid-disk-metrics = {
    serviceConfig = {
      ProgramArguments = [
        "/bin/bash"
        "/Users/${vars.user.name}/${vars.paths.homeLab}/scripts/unraid-disk-metrics.sh"
      ];
      RunAtLoad = true;
      StartInterval = 600;
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/unraid-disk-metrics.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/unraid-disk-metrics.log";
    };
  };

  # AdGuard's query volume and filter lists → node_exporter textfile (home-lab scripts/adguard-stats.sh).
  launchd.user.agents.adguard-stats = {
    serviceConfig = {
      ProgramArguments = [
        "/bin/bash"
        "/Users/${vars.user.name}/${vars.paths.homeLab}/scripts/adguard-stats.sh"
      ];
      RunAtLoad = true;
      StartInterval = 300;
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/adguard-stats.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/adguard-stats.log";
    };
  };

  launchd.user.agents.immich-stats = {
    serviceConfig = {
      ProgramArguments = [
        "/bin/bash"
        "/Users/${vars.user.name}/${vars.paths.homeLab}/scripts/immich-stats.sh"
      ];
      RunAtLoad = true;
      StartInterval = 60;
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/immich-stats.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/immich-stats.log";
    };
  };

  # Detect & auto-heal a gluetun tunnel that is broken while Docker insists it is healthy.
  #
  # Incident 2026-08-14: a mains blip took the WAN down; gluetun rode it out by cycling
  # Proton servers and 25 min later was still resolving nothing, while reporting
  # health=healthy FailingStreak=0 RestartCount=0. Its healthcheck runs every 5s with
  # retries=3, but the internal VPN loop keeps partially recovering, so the failing streak
  # flapped 0->2 and never latched at 3. Nothing alerted: these services have no HTTP front
  # door for blackbox, so the whole VPN stack was silently dead for 45 minutes. It then
  # recurred ~26h later. Docker's health status is not a usable signal for this fault.
  #
  # The script therefore probes FUNCTION from inside the netns members, asking two
  # independent questions — can it reach a fixed IP (no DNS anywhere), and can it resolve a
  # name. The pair discriminates a DNS wedge from a dead tunnel from a stranded namespace,
  # which need different fixes. Rationale: home-lab/docs/runbooks/gluetun-dns-wedge.md.
  #
  # 5 min, matching nfs-stale-check: the probe is a few `docker exec`s, and the script
  # confirms a fault over 2 consecutive runs before restarting anything — so a real wedge is
  # healed within ~10 min while gluetun's legitimate few-second gaps mid-server-switch are
  # never mistaken for one. A 30-min cooldown stops a restart loop when Proton is at fault.
  launchd.user.agents.gluetun-health-check = {
    serviceConfig = {
      ProgramArguments = [
        "/bin/bash"
        "/Users/${vars.user.name}/${vars.paths.homeLab}/scripts/gluetun-health-check.sh"
      ];
      RunAtLoad = true;
      StartInterval = 300;
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/gluetun-health-check.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/gluetun-health-check.log";
    };
  };

  # Imports only ID-matched downloads that replace nothing.
  # Gates: home-lab/docs/runbooks/arr-import-blocked.md.
  launchd.user.agents.arr-auto-import = {
    serviceConfig = {
      ProgramArguments = [
        "/bin/bash"
        "/Users/${vars.user.name}/${vars.paths.homeLab}/scripts/arr-auto-import.sh"
        "--apply"
      ];
      RunAtLoad = true;
      StartInterval = 900;
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/arr-auto-import.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/arr-auto-import.log";
    };
  };

  # Runbook: home-lab/docs/runbooks/arr-wrong-language.md.
  launchd.user.agents.arr-language-check = {
    serviceConfig = {
      ProgramArguments = [
        "/bin/bash"
        "/Users/${vars.user.name}/${vars.paths.homeLab}/scripts/arr-language-check.sh"
      ];
      RunAtLoad = false;
      StartCalendarInterval = [
        {
          Weekday = 0;
          Hour = 14;
          Minute = 17;
        }
      ];
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/arr-language-check.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/arr-language-check.log";
    };
  };

  launchd.user.agents.digest-morning = mkScriptAgent "digest-morning" ["digest-run.sh" "morning"] {
    StartCalendarInterval = [
      {
        Hour = 4;
        Minute = 15;
      }
    ];
  };
  launchd.user.agents.market-alert = mkScriptAgent "market-alert" ["digest-run.sh" "market-alert"] {
    StartCalendarInterval = map (hour: {
      Hour = hour;
      Minute = 0;
    }) (lib.range 7 22);
  };
  launchd.user.agents.lab-report = mkScriptAgent "lab-report" ["digest-run.sh" "lab"] {
    StartCalendarInterval = [
      {
        Weekday = 0;
        Hour = 6;
        Minute = 30;
      }
    ];
  };
  launchd.user.agents.notes-pull = mkScriptAgent "notes-pull" ["notes-pull.sh"] {
    StartInterval = 3600;
  };
  launchd.user.agents.alert-triage = mkScriptAgent "alert-triage" ["alert-triage.sh"] {
    StartInterval = 300;
  };

  # 8767: 8765 is OrbStack's. Never bind 0.0.0.0: the login header
  # is only trustworthy behind `tailscale serve`, which is a manual command (runbook).
  # PATH: the ingester shells out to `hc`, which lives in ~/.local/bin.
  # Runbook: home-lab/docs/runbooks/dradis.md.
  launchd.user.agents.dradis = {
    serviceConfig = {
      ProgramArguments = [
        "/etc/profiles/per-user/${vars.user.name}/bin/uv"
        "run"
        "--project"
        "/Users/${vars.user.name}/Git/dradis"
        "dradis"
        "serve"
        "--host"
        "127.0.0.1"
        "--port"
        "8767"
      ];
      EnvironmentVariables = {
        DRADIS_DB = "/Users/${vars.user.name}/home-lab-config/dradis/dradis.db";
        DRADIS_GITHUB_CONFIG = "/Users/${vars.user.name}/Git/dradis/deploy/github.toml";
        DRADIS_LOGINS_FILE = "/Users/${vars.user.name}/.config/dradis/logins";
        DRADIS_VAPID_FILE = "/Users/${vars.user.name}/.config/dradis/vapid.json";
        DRADIS_PUSHOVER_FILE = "/Users/${vars.user.name}/.config/dradis/pushover.json";
        DRADIS_VAULT = "/Users/${vars.user.name}/Git/notes";
        DRADIS_SERVICES_YAML = "/Users/${vars.user.name}/${vars.paths.homeLab}/homepage/services.yaml";
        DRADIS_INTERESTS_FILE = "/Users/${vars.user.name}/home-lab-config/digest/state/interests.json";
        DRADIS_TODAY_FILE = "/Users/${vars.user.name}/home-lab-config/digest/state/today.html";
        # Empty disables the form, which needs Hermes.
        DRADIS_RESEARCH_CMD = "";
        DRADIS_GRAFANA_URL = "https://grafana.grehg2.xyz";
        PATH = "/Users/${vars.user.name}/.local/bin:/etc/profiles/per-user/${vars.user.name}/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin";
      };
      RunAtLoad = true;
      KeepAlive = true;
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/dradis.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/dradis.log";
    };
  };

  launchd.user.agents.workbench = {
    script = ''
      env_file="$HOME/.config/workbench/env"
      # Quiet until its first deploy.
      [ -f "$env_file" ] && cd "$HOME/workbench/app/current" || exit 0
      set -a
      . "$env_file"
      # It trusts a login header.
      HOST=127.0.0.1
      exec ${pkgs.nodejs_24}/bin/node src/server/main.ts
    '';
    serviceConfig = {
      EnvironmentVariables = {
        PORT = "8787";
        WORKBENCH_DB = "/Users/${vars.user.name}/home-lab-config/workbench/workbench.db";
      };
      RunAtLoad = true;
      KeepAlive.SuccessfulExit = false;
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/workbench.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/workbench.log";
    };
  };

  # Tier-1 backup: the ~210 MB of ${SERVER_CONFIG_BASE} that genuinely cannot be
  # regenerated — the Zigbee pairing database and coordinator NVRAM, zwave-js-ui's S2
  # security keys, Home Assistant's .storage, the *arr databases, Plex's Preferences.xml.
  # Losing any of it means re-pairing every Zigbee and Z-Wave device by hand. Everything
  # else under that directory (~21 GB of Plex/Jellyfin/linuxgsm cache) is deliberately not
  # backed up: losing it costs time, not information.
  #
  # Two independent restic repositories, not `restic copy` — unraid (on-LAN, parity) and
  # fob (a Pi with an external disk, offsite). Independent so a corrupt repo or a password
  # mistake cannot propagate, and offsite because Unraid is in the same building as
  # dungeon. Rationale + restore procedure: home-lab/docs/runbooks/backup-tier1.md.
  #
  # 03:30, and RunAtLoad is deliberately FALSE — the two differences from every sibling
  # agent here, both for the same reason. This one is not a watchdog; each run stages
  # ~205 MB and pushes it over sftp to two hosts, and it notifies on *every* run including
  # success. RunAtLoad would fire a full two-destination backup on every darwin-rebuild and
  # every login, which is both wasteful and the fastest way to train you to ignore the
  # notification that is the whole staleness-detection mechanism. Overlap is safe
  # regardless: the script takes a single-flight lock and steals it only when stale.
  launchd.user.agents.backup-tier1 = {
    serviceConfig = {
      ProgramArguments = [
        "/bin/bash"
        "/Users/${vars.user.name}/${vars.paths.homeLab}/scripts/backup-tier1.sh"
      ];
      RunAtLoad = false;
      StartCalendarInterval = [
        {
          Hour = 3;
          Minute = 30;
        }
      ];
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/backup-tier1.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/backup-tier1.log";
    };
  };

  # Unraid's irreplaceable shares → encrypted restic repos on fob and B2.
  # restic runs on Unraid; this only triggers and reports.
  # Rationale: home-lab/docs/runbooks/backup-offsite.md.
  launchd.user.agents.backup-offsite = {
    serviceConfig = {
      ProgramArguments = [
        "/bin/bash"
        "/Users/${vars.user.name}/${vars.paths.homeLab}/scripts/backup-offsite.sh"
      ];
      # Starts a backup; never on rebuild. After Tier 1.
      RunAtLoad = false;
      StartCalendarInterval = [
        {
          Hour = 4;
          Minute = 30;
        }
      ];
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/backup-offsite.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/backup-offsite.log";
    };
  };

  # Newest snapshot of every backup repo → node_exporter textfile.
  # Grafana alerts when one goes stale.
  launchd.user.agents.backup-snapshot-probe = {
    serviceConfig = {
      ProgramArguments = [
        "/bin/bash"
        "/Users/${vars.user.name}/${vars.paths.homeLab}/scripts/backup-snapshot-probe.sh"
      ];
      RunAtLoad = false;
      StartCalendarInterval = [
        {
          Hour = 9;
          Minute = 0;
        }
      ];
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/backup-snapshot-probe.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/backup-snapshot-probe.log";
    };
  };

  # Weekly forget --prune of bree's append-only backup repo, the only deleter.
  # Runbook: home-lab/docs/bree-backup.md.
  launchd.user.agents.backup-bree-prune = {
    serviceConfig = {
      ProgramArguments = [
        "/bin/bash"
        "/Users/${vars.user.name}/Git/home-lab/scripts/backup-bree-prune.sh"
      ];
      RunAtLoad = false;
      StartCalendarInterval = [
        {
          Weekday = 0;
          Hour = 5;
          Minute = 30;
        }
      ];
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/backup-bree-prune.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/backup-bree-prune.log";
    };
  };

  # Files stuck in paperless's inbox -> node_exporter textfile; Grafana alerts.
  # Runbook: home-lab/docs/runbooks/paperless-inbox-stuck.md.
  launchd.user.agents.paperless-inbox-check = {
    serviceConfig = {
      ProgramArguments = [
        "/bin/bash"
        "/Users/${vars.user.name}/${vars.paths.homeLab}/scripts/paperless-inbox-check.sh"
      ];
      RunAtLoad = true;
      StartInterval = 600;
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/paperless-inbox-check.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/paperless-inbox-check.log";
    };
  };

  # Weekly document_exporter, before the 04:30 offsite job carries the export to fob.
  # Runbook: home-lab/docs/runbooks/paperless-export-failed.md.
  launchd.user.agents.paperless-export = {
    serviceConfig = {
      ProgramArguments = [
        "/bin/bash"
        "/Users/${vars.user.name}/${vars.paths.homeLab}/scripts/paperless-export.sh"
      ];
      RunAtLoad = false;
      StartCalendarInterval = [
        {
          Weekday = 0;
          Hour = 2;
          Minute = 30;
        }
      ];
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/paperless-export.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/paperless-export.log";
    };
  };

  # Monthly: restore from every backup repo and verify it.
  # Read-only (--no-lock); clear of 03:30 and 04:30.
  launchd.user.agents.backup-restore-drill = {
    serviceConfig = {
      ProgramArguments = [
        "/bin/bash"
        "/Users/${vars.user.name}/${vars.paths.homeLab}/scripts/backup-restore-drill.sh"
      ];
      RunAtLoad = false;
      StartCalendarInterval = [
        {
          Day = 1;
          Hour = 10;
          Minute = 0;
        }
      ];
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/backup-restore-drill.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/backup-restore-drill.log";
    };
  };

  # Staggered by an hour so two scrapes don't share a minute through the same tunnel.
  # Uncanny is bimonthly and waits for an issue to finish releasing, so it is a no-op on
  # all but about six mornings a year — see its README.
  launchd.user.agents.clarkesworld-run = mkPeriodicalAgent "clarkesworld" 9;
  launchd.user.agents.uncanny-run = mkPeriodicalAgent "uncanny" 10;

  # Watch the settings that live OUTSIDE the home-lab repo and revert SILENTLY.
  #
  # The other six agents here all watch infrastructure — is the tunnel up, is the port
  # synced, is NFS alive, is mains up, did the backup run. Between them they cover that
  # well. None of them can see a CONFIGURATION that has quietly become wrong, and that is
  # the class that has actually been costing time:
  #
  #   • Prowlarr's app sync pointed at `sonarr:8989` after gluetun's DOT=off removed local
  #     name resolution. Dead for a day; /api/v1/health returned [] the whole time.
  #   • Ombi's Sonarr/Radarr integration pointed at a DHCP address dungeon had lost, with
  #     Ssl:true and an Ip already containing "http://" — it was building
  #     https://http://192.168.1.174:8082 and could never have worked. Broken for MONTHS.
  #   • SABnzbd's host_whitelist had no `gluetun` entry, so exportarr was one deploy from
  #     losing 27 metric series to a 403 — a *successful* HTTP transaction.
  #
  # Every one is a healthy service faithfully doing the wrong thing: no probe moves, no
  # restart count changes, no cAdvisor metric shifts.
  #
  # 🚨 READ-ONLY BY CONSTRUCTION, and that is the whole licence to run it unattended. It
  # never restarts a container, never PUTs to an app, never writes outside its own state
  # dir. The other agents auto-heal because restarting a container is cheap, idempotent and
  # obviously reversible; repairing config drift means writing to app databases, and drift
  # usually means something ELSE changed — which you want to know about rather than have
  # papered over at 06:15. So it reports and the repair stays a command you approve.
  # scripts/tests/config-drift-check.test.sh asserts the read-only property against the
  # source rather than trusting the comment.
  #
  # Daily, not hourly: these settings change when a human or a deploy changes them, so a
  # tighter interval would buy nothing and cost a Pushover throttle. A persisting finding
  # re-alerts only every 72h; a NEW finding alerts immediately.
  # Rationale + per-finding fixes: home-lab/docs/runbooks/config-drift.md.
  launchd.user.agents.config-drift-check = {
    serviceConfig = {
      ProgramArguments = [
        "/bin/bash"
        "/Users/${vars.user.name}/${vars.paths.homeLab}/scripts/config-drift-check.sh"
      ];
      # false: a nix-darwin rebuild is not a reason to audit config, and RunAtLoad would
      # fire it mid-deploy when services are legitimately half-up.
      RunAtLoad = false;
      StartCalendarInterval = [
        {
          Hour = 6;
          Minute = 15;
        }
      ];
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/config-drift-check.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/config-drift-check.log";
    };
  };

  # Daily service audit: coverage gaps, stale exemptions, new upstream releases. It speaks
  # only on change, at Pushover priority -1, and is read-only toward the lab. A pi worker
  # triages each new release once. After the 06:15 drift check so a bad morning reads in order.
  # Rationale: home-lab/docs/runbooks/service-audit.md.
  launchd.user.agents.service-audit-check = {
    serviceConfig = {
      ProgramArguments = [
        "/bin/bash"
        "/Users/${vars.user.name}/${vars.paths.homeLab}/scripts/service-audit-check.sh"
      ];
      # false: mid-deploy the compose file is legitimately half-applied.
      RunAtLoad = false;
      StartCalendarInterval = [
        {
          Hour = 7;
          Minute = 30;
        }
      ];
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/service-audit-check.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/service-audit-check.log";
    };
  };

  # Daily lab sweep (home-lab scripts/lab-sweep.sh): a shell gate, then Claude only for
  # alerts no sweep has reported this week; Sundays run ungated. Rationale: home-lab #197.
  launchd.user.agents.lab-sweep = {
    serviceConfig = {
      ProgramArguments = [
        "/bin/bash"
        "/Users/${vars.user.name}/${vars.paths.homeLab}/scripts/lab-sweep.sh"
      ];
      RunAtLoad = false;
      StartCalendarInterval = [
        {
          Hour = 9;
          Minute = 40;
        }
      ];
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/lab-sweep.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/lab-sweep.log";
    };
  };

  # Off: RAM goes to the model (home-lab docs/local-llms.md)
  # The symlink + jq-merge + restart logic lives in modules/darwin/omlx.nix.
  services.omlxDeploy = {
    enable = true;
    cacheSize = "0";
    # oMLX 0.7.0's balanced tier left 19.8 GB for a 20 GB model;
    # 27 GB is Apple's GPU cap, what 0.7.0rc1 allowed.
    memoryCeilingGB = 27;
    # Hands the model's RAM back to Frigate between bursts.
    idleTimeoutSeconds = 600;
    # Only lightModel: a heavy model would not fit beside Docker and Frigate.
    lightModel = {
      dir = "Qwen4-35B-A3B-oQ3h-mtp";
      repo = "Jundot/Qwen4-35B-A3B-oQ3h-mtp";
    };
  };

  # Dungeon-specific activation: clamshell-sleep prevention and NFS mount points.
  # NOTE: Uses postActivation (not custom names) because nix-darwin only runs well-known activation script names.
  #
  # Wrapped in a subshell for two reasons. nix-darwin concatenates every
  # module's postActivation.text into ONE bash script, so a bare
  # `set -euo pipefail` here would silently impose those options on every
  # fragment ordered after this one (modules/darwin/omlx.nix's mkAfter block,
  # modules/darwin/common.nix's defaults) — none of which were written for
  # them. And with `set -e` inside a shared script, any failure below would
  # abort those fragments too. The subshell scopes the options and the `||`
  # turns a failure into a warning, so a broken step here can't take the rest
  # of activation down with it.
  system.activationScripts.postActivation.text = ''
    (
      set -euo pipefail  # Exit on error, undefined vars, and pipeline failures

      # Prevent clamshell sleep on Apple Silicon (lid-close with no external display).
      # See the detailed explanation in the power.sleep section above.
      #
      # nix-darwin doesn't expose these pmset settings declaratively, so we set them here.
      #   disablesleep 1  — undocumented pmset flag that prevents ALL sleep, including
      #                     the hardware-level clamshell sleep on Apple Silicon. This is
      #                     the critical setting — without it, closing the lid kills
      #                     OrbStack and all Docker containers. Shows as "SleepDisabled 1"
      #                     in `pmset -g`. See: https://github.com/Moarram/wake
      #   standby 0       — disable standby (deep sleep after prolonged idle)
      #   hibernatemode 0 — disable writing RAM to disk and sleeping
      #   autopoweroff 0  — disable auto power-off after prolonged standby
      # -a applies to all power sources (AC and battery).
      pmset -a disablesleep 1 standby 0 hibernatemode 0 autopoweroff 0

      # Create NFS mount points
      mkdir -p /Volumes/unraid-data
      mkdir -p /Volumes/fob-backup

      sudo -H -u "${vars.user.name}" mkdir -p "/Users/${vars.user.name}/home-lab-config"
    ) || echo "WARNING: dungeon post-activation block failed (see above); continuing."
  '';

  # Keep ~/Git/home-lab checked out and current. dungeon runs
  # scripts/nfs-stale-check.sh out of that repo (see the watchdog agent below),
  # so it has to exist on disk.
  #
  # This is a user agent rather than part of postActivation on purpose: as the
  # user it has the ssh-agent, so the old `sudo -H -u` trampoline and the SSH
  # pre-flight probe that guarded it are both gone, and a GitHub auth failure
  # can no longer abort a `darwin-rebuild switch`. Runs at login and every 6h.
  launchd.user.agents.home-lab-sync = {
    serviceConfig = {
      ProgramArguments = [
        "/bin/bash"
        "/Users/${vars.user.name}/${vars.paths.toolbox}/bin/home-lab-sync.sh"
      ];
      RunAtLoad = true;
      StartInterval = 21600; # 6h
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/home-lab-sync.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/home-lab-sync.log";
    };
  };

  # One-time setup before these can serve: nixos/docs/darwin-post-deploy.md.
  launchd.user.agents.claude-rc-toolbox = mkClaudeRcAgent "toolbox";
  launchd.user.agents.claude-rc-home-lab = mkClaudeRcAgent "home-lab";
  launchd.user.agents.claude-rc-ccs = mkClaudeRcAgent "ccs";
  launchd.user.agents.claude-rc-notes = mkClaudeRcAgent "notes";
  launchd.user.agents.claude-rc-blurts-server = mkClaudeRcAgent "blurts-server";

  # ---------------------------------------------------------------------------
  # Monitoring exporters for the home-lab Prometheus/Grafana stack.
  # These run NATIVELY (not as containers) so they report the real Mac — a
  # containerised exporter only sees OrbStack's Linux VM. Prometheus scrapes them
  # over host.docker.internal, so they bind 0.0.0.0. Packages: ../../modules/darwin/homebrew-server.nix.
  # ---------------------------------------------------------------------------

  # Host metrics: CPU, filesystem, disk I/O, network, load, uptime + the battery
  # textfile collector (fed by bin/mac-battery-textfile.sh below).
  launchd.user.agents.node-exporter = {
    command = "/opt/homebrew/bin/node_exporter --web.listen-address=0.0.0.0:9100 --collector.textfile.directory=/Users/${vars.user.name}/.local/state/node_exporter";
    serviceConfig = {
      RunAtLoad = true;
      KeepAlive = true;
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/node-exporter.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/node-exporter.log";
    };
  };

  # Apple-Silicon metrics: CPU/GPU/ANE power, temperature, fan, RAM, utilization.
  # macmon's default serve port (9090) collides with Prometheus, so use 9101.
  launchd.user.agents.macmon = {
    command = "/opt/homebrew/bin/macmon serve --port 9101";
    serviceConfig = {
      RunAtLoad = true;
      KeepAlive = true;
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/macmon.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/macmon.log";
    };
  };

  # Native Glances web UI on the same port the old container used (61208), so the
  # Caddy @glances route + Homepage tile keep working but now show the real Mac.
  # If `glances -w` fails for missing web deps, reinstall glances with web support.
  launchd.user.agents.glances = {
    command = "/opt/homebrew/bin/glances -w --bind 0.0.0.0 --port 61208";
    serviceConfig = {
      RunAtLoad = true;
      KeepAlive = true;
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/glances.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/glances.log";
    };
  };

  # Battery % + power source (pmset) for node_exporter's textfile collector —
  # node_exporter has no battery collector on macOS, so we shell out every 60s.
  launchd.user.agents.mac-battery-textfile = {
    serviceConfig = {
      ProgramArguments = [
        "/bin/bash"
        "/Users/${vars.user.name}/${vars.paths.toolbox}/bin/mac-battery-textfile.sh"
      ];
      RunAtLoad = true;
      StartInterval = 60;
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/mac-battery-textfile.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/mac-battery-textfile.log";
    };
  };

  # Real swap traffic and pressure; home-lab's dungeon-memory-pressure alert.
  launchd.user.agents.mac-memory-textfile = {
    serviceConfig = {
      ProgramArguments = [
        "/bin/bash"
        "/Users/${vars.user.name}/${vars.paths.toolbox}/bin/mac-memory-textfile.sh"
      ];
      RunAtLoad = true;
      StartInterval = 60;
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/mac-memory-textfile.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/mac-memory-textfile.log";
    };
  };

  # Which models each Mac's oMLX holds; home-lab's LLM Gateway dashboard.
  launchd.user.agents.omlx-textfile = {
    serviceConfig = {
      ProgramArguments = [
        "/usr/bin/python3"
        "/Users/${vars.user.name}/${vars.paths.toolbox}/bin/omlx-textfile.py"
      ];
      RunAtLoad = true;
      StartInterval = 60;
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/omlx-textfile.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/omlx-textfile.log";
    };
  };

  # The Nix cache's size and activity; home-lab's Nix Cache dashboard.
  launchd.user.agents.attic-textfile = {
    serviceConfig = {
      ProgramArguments = [
        "/usr/bin/python3"
        "/Users/${vars.user.name}/${vars.paths.toolbox}/bin/attic-textfile.py"
      ];
      RunAtLoad = true;
      StartInterval = 60;
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/attic-textfile.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/attic-textfile.log";
    };
  };

  home-manager.users.${vars.user.name} = {
    home.packages = with pkgs; [nix-tree lazydocker duf gping trippy];
    custom.programs.pi.machine = "dungeon";
  };

  # Nightly pi config check, no LLM. Pushover only on a problem.
  launchd.user.agents.pi-doctor = {
    serviceConfig = {
      ProgramArguments = [
        "/Users/${vars.user.name}/${vars.paths.toolbox}/bin/pi-doctor.py"
        "--push"
      ];
      EnvironmentVariables.PATH = "/etc/profiles/per-user/${vars.user.name}/bin:/Users/${vars.user.name}/.nix-profile/bin:/opt/homebrew/bin:/usr/bin:/bin:/Users/${vars.user.name}/${vars.paths.homeLab}/bin";
      StartCalendarInterval = [
        {
          Hour = 7;
          Minute = 0;
        }
      ];
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/pi-doctor.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/pi-doctor.log";
    };
  };

  # ---------------------------------------------------------------------------
  # Frigate object detection on the Apple Neural Engine.
  # Frigate runs in OrbStack's Linux VM, which can't reach the ANE — so the
  # detector (frigate-nvr/apple-silicon-detector) runs NATIVELY here and Frigate
  # connects from the container over ZMQ/TCP (config: detectors.type=zmq,
  # endpoint=tcp://host.docker.internal:5555). This moves the single biggest
  # CPU consumer (CPU inference was ~64% of Frigate's load) onto the Neural
  # Engine. Run in AUTO mode: Frigate ships the yolov9 model over ZMQ on connect.
  # Manual one-time install (not auto-cloned — see darwin-post-deploy.md):
  #   git clone https://github.com/frigate-nvr/apple-silicon-detector ~/Git/apple-silicon-detector
  #   cd ~/Git/apple-silicon-detector && /opt/homebrew/bin/python3.11 -m venv venv
  #   ./venv/bin/pip3 install -r requirements.txt
  launchd.user.agents.frigate-detector = {
    serviceConfig = {
      ProgramArguments = [
        "/Users/${vars.user.name}/Git/apple-silicon-detector/venv/bin/python3"
        "-u"
        "/Users/${vars.user.name}/Git/apple-silicon-detector/detector/zmq_onnx_client.py"
      ];
      WorkingDirectory = "/Users/${vars.user.name}/Git/apple-silicon-detector";
      RunAtLoad = true;
      KeepAlive = true;
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/frigate-detector.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/frigate-detector.log";
    };
  };
}
