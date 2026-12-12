# Qwen4-35B-A3B on the 3080: attention on GPU, experts in RAM.
# Tuning history and sources: Greg's note qwen4-llama-cpp-tuning-bree.
#
# Off 20:00-23:00 so Sunshine's NVENC gets VRAM; see nixos/CLAUDE.md.
# By hand, no password: `llm on|off|factory|status`. The API at http://127.0.0.1:8080/v1
# needs the bearer key in /etc/llama-cpp-api-key.
{
  config,
  inputs,
  lib,
  pkgs,
  vars,
  ...
}: let
  # Main nixpkgs' llama.cpp predates Qwen4 support.
  pkgsLlama = import inputs.nixpkgs-llama {
    inherit (pkgs.stdenv.hostPlatform) system;
    config.allowUnfree = true;
  };
  # Root-only, not in git.
  keyFile = "/etc/llama-cpp-api-key";
  hold = "/var/lib/llm/hold";

  llm = pkgs.writeShellApplication {
    name = "llm";
    runtimeInputs = [pkgs.systemd pkgs.glib pkgs.procps pkgs.python3 pkgs.coreutils];
    text = ''
      hold=${hold}
      nvidia_smi=${config.hardware.nvidia.package.bin}/bin/nvidia-smi
      # Absent outside a login session; then gamemode can't be running.
      export DBUS_SESSION_BUS_ADDRESS=''${DBUS_SESSION_BUS_ADDRESS:-unix:path=/run/user/$(id -u)/bus}

      # The factory hold is the hold file holding "factory"; it never lapses.
      factory_held() { [ "$(cat "$hold" 2>/dev/null || true)" = factory ]; }

      # Prints the first reason bree is in use; nothing when free.
      # $1: seconds to sample input.
      busy() {
        local n owned
        owned=$(gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
          --method org.freedesktop.DBus.NameHasOwner com.feralinteractive.GameMode 2>/dev/null || true)
        if [ "$owned" = "(true,)" ]; then
          n=$(gdbus call --session --dest com.feralinteractive.GameMode --object-path /com/feralinteractive/GameMode \
            --method org.freedesktop.DBus.Properties.Get com.feralinteractive.GameMode ClientCount 2>/dev/null | tr -dc 0-9 || true)
          if [ "''${n:-0}" -gt 0 ]; then echo "gamemode has $n client(s)"; return; fi
        fi
        if pgrep -f '/reaper SteamLaunch AppId=' >/dev/null; then echo "a Steam game is running"; return; fi
        # Only whether an event arrives, never its content.
        if python3 -I -c '
      import glob, os, select, sys
      fds = []
      for p in glob.glob("/dev/input/event*"):
          try:
              fds.append(os.open(p, os.O_RDONLY | os.O_NONBLOCK))
          except OSError:
              pass
      sys.exit(0 if select.select(fds, [], [], float(sys.argv[1]))[0] else 1)
      ' "''${1:-5}"; then echo "input activity"; return; fi
      }

      case "''${1:-status}" in
        on)
          rm -f "$hold"
          systemctl start llama-cpp ;;
        off)
          touch "$hold"
          systemctl stop llama-cpp ;;
        factory)
          # ComfyUI and Linux renders need the VRAM while bree works for the factory.
          echo factory >"$hold"
          systemctl stop llama-cpp ;;
        status)
          echo "unit: $(systemctl is-active llama-cpp || true)"
          if factory_held; then echo "hold: factory until \`llm on\`"
          elif [ -e "$hold" ]; then echo "hold: manual off until the next 20:00"
          else echo "hold: none"; fi
          echo "vram: $("$nvidia_smi" --query-gpu=memory.used,memory.total --format=csv,noheader 2>/dev/null || echo unknown)"
          echo "busy: $(busy | grep . || echo no)" ;;
        busy)
          busy ;;
        # Timer entry points.
        auto)
          # A hold from before the latest 20:00 has lapsed.
          cutoff=$(date -d "today 20:00" +%s)
          [ "$cutoff" -le "$(date +%s)" ] || cutoff=$(date -d "yesterday 20:00" +%s)
          if [ -e "$hold" ] && ! factory_held && [ "$(stat -c %Y "$hold")" -lt "$cutoff" ]; then rm -f "$hold"; fi
          if [ -e "$hold" ]; then echo "llm: held ($(factory_held && echo factory || echo manual off))"; exit 0; fi
          if systemctl is-active --quiet llama-cpp; then exit 0; fi
          reason=$(busy 60)
          if [ -n "$reason" ]; then echo "llm: delaying: $reason"; exit 0; fi
          # The sample is long; Greg may have run `llm off` meanwhile.
          if [ -e "$hold" ]; then echo "llm: held ($(factory_held && echo factory || echo manual off))"; exit 0; fi
          systemctl start --no-block llama-cpp ;;
        stop)
          systemctl stop llama-cpp ;;
        *)
          echo "usage: llm on|off|factory|status|busy" >&2
          exit 2 ;;
      esac
    '';
  };
in {
  services.llama-cpp = {
    enable = true;
    package = pkgsLlama.llama-cpp.override {cudaSupport = true;};

    # Each key becomes a llama-server flag: `ctx-size = 131072` -> `--ctx-size 131072`.
    settings = {
      # LAN trusted; tailnet gets 8080 (below).
      host = "0.0.0.0";
      # /health stays unauthenticated.
      api-key-file = "/run/credentials/llama-cpp.service/api-key";
      # Fetched by hand: disk lacks room for hf-repo.
      model = "/var/lib/llama-models/qwen4/Qwen4-35B-A3B-UD-Q4_K_M-00001-of-00002.gguf";
      alias = "qwen4-35b-a3b";
      no-mmproj = true;

      # Never set -ngl, -ot or --n-cpu-moe: they disable --fit.
      # Engram stays in RAM, read lazily.
      load-mode = "mmap";
      lazy-mode = "on";

      ctx-size = 131072;
      cache-type-k = "q8_0";
      cache-type-v = "q8_0";
      flash-attn = "on";
      # One agent stream; saves state memory.
      parallel = 1;

      # Prefill streams RAM experts once per ubatch.
      batch-size = 4096;
      ubatch-size = 4096;
      # Keeps decode speed with ubatch 4096.
      spec-draft-n-ubatch = 512;

      # Depth 1 beats 2 with experts in RAM.
      spec-type = "draft-mtp";
      spec-draft-n-max = 1;

      # Needed for tool calling.
      jinja = true;
      # Physical cores only; SMT doesn't help decode.
      threads = 8;

      # Qwen's recommended thinking-mode sampling.
      temp = 1.0;
      top-p = 0.95;
      top-k = 20;
      min-p = 0;
    };
  };

  systemd.tmpfiles.rules = [
    # Greg writes models; the DynamicUser service only reads.
    "d /var/lib/llama-models 0755 ${vars.user.name} users -"
    "d /var/lib/llm 0755 ${vars.user.name} users -"
  ];
  systemd.services.llama-cpp = {
    # The timer starts it, not boot.
    wantedBy = lib.mkForce [];
    # DynamicUser can't read root files.
    serviceConfig.LoadCredential = "api-key:${keyFile}";
    # Skip, don't crash-loop, without either.
    unitConfig.ConditionPathExists = [config.services.llama-cpp.settings.model keyFile];
  };

  # The hold is a file; `llm auto` expires it.
  environment.systemPackages = [llm];

  systemd.services.llm-auto = {
    description = "Start the LLM if bree is free";
    serviceConfig = {
      Type = "oneshot";
      User = vars.user.name;
      SupplementaryGroups = ["input"];
      ExecStart = "${llm}/bin/llm auto";
    };
  };
  systemd.timers.llm-auto = {
    wantedBy = ["timers.target"];
    timerConfig.OnCalendar = "*-*-* 00..19,23:00:00";
  };

  systemd.services.llm-evening = {
    description = "Stop the LLM for the evening";
    serviceConfig = {
      Type = "oneshot";
      User = vars.user.name;
      ExecStart = "${llm}/bin/llm stop";
    };
  };
  systemd.timers.llm-evening = {
    wantedBy = ["timers.target"];
    timerConfig.OnCalendar = "*-*-* 20:00:00";
  };

  # The LiteLLM gateway on dungeon calls it.
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [8080];

  # Games need the VRAM the model holds.
  programs.gamemode.settings.custom.start = "${llm}/bin/llm stop";

  # Steam games skip gamemode; catch Steam's reaper.
  systemd.user.services.steam-gamemode = {
    description = "Put Steam games in gamemode";
    wantedBy = ["graphical-session.target"];
    partOf = ["graphical-session.target"];
    path = [pkgs.procps pkgs.glib];
    script = ''
      seen=" "
      while sleep 5; do
        for pid in $(pgrep -f '/reaper SteamLaunch AppId='); do
          case "$seen" in *" $pid "*) continue ;; esac
          seen="$seen$pid "
          # gamemoded forgets dead pids itself.
          gdbus call --session --dest com.feralinteractive.GameMode \
            --object-path /com/feralinteractive/GameMode \
            --method com.feralinteractive.GameMode.RegisterGame "$pid" || true
        done
      done
    '';
  };

  # Lets Greg start/stop it without sudo (and from a Stream Deck button).
  security.polkit.extraConfig = ''
    polkit.addRule(function (action, subject) {
      if (action.id == "org.freedesktop.systemd1.manage-units" &&
          action.lookup("unit") == "llama-cpp.service" &&
          subject.user == "${vars.user.name}") {
        return polkit.Result.YES;
      }
    });
  '';
}
