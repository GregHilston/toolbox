{
  config,
  lib,
  pkgs,
  vars,
  ...
}: let
  cfg = config.services.omlxDeploy;
  user = vars.user.name;
  host = config.networking.hostName;

  modelDir = "/Users/${user}/${vars.paths.toolbox}/dot/omlx/.omlx/models";

  # Per-host oMLX settings overlay, generated from this host's cacheSize and
  # user. Deep-merged (jq) onto the shared base settings.json during activation.
  # This replaces the old per-host dot/omlx-<host> stow packages; the model
  # block also fixes the base tpl's hardcoded username (e.g. citadel).
  settingsOverlay = pkgs.writeText "omlx-settings-overlay-${host}.json" (builtins.toJSON ({
      cache = {
        enabled = true;
        ssd_cache_dir = "/Users/${user}/.omlx/kv-cache";
        ssd_cache_max_size = "auto";
        hot_cache_max_size = cfg.cacheSize;
        initial_cache_blocks = 256;
      };
      model = {
        model_dirs = [modelDir];
        model_dir = modelDir;
      };
      # Otherwise a long prefill stalls short requests.
      scheduler.chunked_prefill = true;
    }
    // lib.optionalAttrs (cfg.memoryCeilingGB != null) {
      memory = {
        memory_guard_tier = "custom";
        memory_guard_custom_ceiling_gb = cfg.memoryCeilingGB;
      };
    }
    // lib.optionalAttrs (cfg.idleTimeoutSeconds != null) {
      idle_timeout.idle_timeout_seconds = cfg.idleTimeoutSeconds;
    }));

  piProviders = (builtins.fromJSON (builtins.readFile ../../../dot/pi/.pi/agent/models.json.tpl)).providers;
  piProvider = piProviders.${host} or piProviders.omlx;

  modelsManifest = pkgs.writeText "omlx-models-${host}.manifest" (lib.concatStrings
    (lib.mapAttrsToList (dir: repo: "${dir} ${repo}\n")
      ({${cfg.lightModel.dir} = cfg.lightModel.repo;} // cfg.models)));
in {
  options.services.omlxDeploy = {
    enable = lib.mkEnableOption ''
      oMLX config deployment on this Darwin host: symlink model_settings.json
      into ~/.omlx, merge the base settings.json with the nix-generated per-host
      overlay via jq, and restart the launchd agent to pick up the new settings
    '';

    models = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = {};
      example = {"Qwen3.6-35B-A3B-4bit" = "mlx-community/Qwen3.6-35B-A3B-4bit";};
      description = ''
        Extra models this host must have, beyond lightModel: local directory
        name -> Hugging Face repo. Activation fetches missing ones in the
        background with bin/omlx-models.sh (log: ~/Library/Logs/omlx-models.log).
        Undeclared models are reported, never deleted. Which model goes where,
        and why: dot/omlx/docs/model-evaluation.md.
      '';
    };

    lightModel = {
      dir = lib.mkOption {
        type = lib.types.str;
        default = "Qwen3.6-35B-A3B-4bit";
        description = ''
          The everyday model every oMLX host gets, as its directory name and so
          its oMLX model id. pi defaults to it. Change it here when
          an evaluation picks a new one; every host follows on its next deploy.
        '';
      };
      repo = lib.mkOption {
        type = lib.types.str;
        default = "mlx-community/Qwen3.6-35B-A3B-4bit";
        description = "Hugging Face repo lightModel.dir is downloaded from.";
      };
    };

    memoryCeilingGB = lib.mkOption {
      type = lib.types.nullOr lib.types.number;
      default = null;
      example = 27;
      description = ''
        Fixed ceiling for oMLX's memory guard, in GB. Null keeps oMLX's own
        tier. Set it where the tier's dynamic ceiling, which counts a VM's
        memory as taken, refuses a model that fits (dungeon). A fixed ceiling
        never evicts for other apps' pressure; pair it with idleTimeoutSeconds
        where that matters (citadel).
      '';
    };

    idleTimeoutSeconds = lib.mkOption {
      type = lib.types.nullOr lib.types.ints.positive;
      default = null;
      example = 1800;
      description = ''
        Unload a model after this long idle, for models without their own
        ttl_seconds in model_settings.json (engine_pool.py check_ttl_expirations
        falls back to it). Null keeps models resident until memory pressure.
      '';
    };

    cacheSize = lib.mkOption {
      type = lib.types.str;
      example = "8GB";
      description = ''
        Hot-cache size (hot_cache_max_size) for this host. This is authoritative:
        it is baked into the nix-generated settings overlay that is jq-merged onto
        the base settings.json during activation.
      '';
    };
  };

  config = {
    assertions = lib.optional cfg.enable {
      assertion = builtins.any (m: lib.removeSuffix ":lab" m.id == cfg.lightModel.dir) piProvider.models;
      message = "dot/pi/.pi/agent/models.json.tpl does not offer ${host}'s model ${cfg.lightModel.dir}";
    };

    # Activation scripts for oMLX on Darwin hosts.
    #
    # nix-darwin concatenates every postActivation.text fragment into ONE bash
    # script, so ordering is controlled with mkBefore/mkAfter:
    #   * mkBefore — deploy settings.json early, before host-specific blocks
    #     (pmset, NFS, repo clones) that may depend on a running oMLX.
    #   * mkAfter  — create model-variant symlinks last, after deploy.
    system.activationScripts.postActivation.text = lib.mkMerge [
      # ── Deploy: symlink model_settings.json + jq settings merge + agent restart
      (lib.mkIf cfg.enable (lib.mkBefore ''
        # Deploy oMLX config into ~/.omlx. The only repo file that needs to live
        # there is model_settings.json (symlinked below); settings.json is
        # written by the jq merge; cache/logs/models are runtime or referenced by
        # absolute path. See ~/Git/toolbox/dot/omlx/README.md.
        export PATH="${pkgs.jq}/bin:$PATH"
        TOOLBOX="/Users/${user}/${vars.paths.toolbox}/dot"
        OMLX_DIR="/Users/${user}/.omlx"
        mkdir -p "$OMLX_DIR"

        # Symlink the repo-managed model_settings.json into ~/.omlx. We use a
        # direct ln (not stow) so nothing gets symlinked into the repo working
        # tree — a bare `stow` from dot/ targets the parent (the repo), not $HOME.
        ln -sfn "$TOOLBOX/omlx/.omlx/model_settings.json" "$OMLX_DIR/model_settings.json"
        ln -sfn "$TOOLBOX/omlx/.omlx/model_profiles.json" "$OMLX_DIR/model_profiles.json"

        # Merge base settings.json + this host's nix-generated overlay →
        # ~/.omlx/settings.json. Write to a temp file first, then mv into place:
        # avoids truncating the source if ~/.omlx/settings.json is a stale symlink
        # pointing back to it, and is atomic (the old file survives if jq fails).
        OMLX_SETTINGS="$OMLX_DIR/settings.json"
        jq -s '.[0] * .[1]' \
          "$TOOLBOX/omlx/.omlx/settings.json" \
          ${settingsOverlay} \
          > "$OMLX_SETTINGS.tmp"

        # Restart only when the merged settings actually changed.
        #
        # `-k` kills and restarts, and this ran unconditionally on every
        # activation — so any `just deploy`, for a cask or a launchd agent
        # unrelated to inference, dropped every in-flight request and wiped the
        # prefix cache. A Hermes bot mid-turn loses it and then
        # re-prefills ~70k tokens per turn against a cold cache. It cost an
        # hour of a three-hour run on 2026-09-21 to notice.
        # model_settings.json is a symlink into the repo, so a pull changes what
        # oMLX would load without changing settings.json at all. Comparing only
        # the merge meant "unchanged — left running" while the running server
        # held a stale context bound, which the harness then disagreed with.
        MODEL_STAMP="$OMLX_DIR/.model_settings.sha"
        # oMLX reads profiles only at startup.
        MODEL_NOW="$(cat "$TOOLBOX/omlx/.omlx/model_settings.json" "$TOOLBOX/omlx/.omlx/model_profiles.json" 2>/dev/null | shasum -a 256 | cut -d" " -f1)"
        MODEL_WAS="$(cat "$MODEL_STAMP" 2>/dev/null || true)"

        OMLX_SVC="gui/$(id -u ${user})/org.nixos.omlx"
        # Homebrew's service would hold port 8000.
        if launchctl print "gui/$(id -u ${user})/sh.brew.omlx" >/dev/null 2>&1; then
          if sudo -H -u ${user} /opt/homebrew/bin/brew services stop omlx >/dev/null 2>&1; then
            echo "✓ stopped Homebrew's oMLX service (sh.brew.omlx); org.nixos.omlx serves"
          else
            echo "⚠ sh.brew.omlx is loaded and would not stop: run brew services stop omlx"
          fi
        fi
        if cmp -s "$OMLX_SETTINGS.tmp" "$OMLX_SETTINGS" && [ "$MODEL_NOW" = "$MODEL_WAS" ]; then
          rm -f "$OMLX_SETTINGS.tmp"
          # Not `-k`: starts it if it is down, no-op if it is up. Its exit code
          # is the only evidence the service exists at all, so do not discard it
          # and then claim success.
          if launchctl kickstart "$OMLX_SVC" >/dev/null 2>&1; then
            echo "✓ oMLX config unchanged for ${host} — left running"
          else
            echo "⚠ oMLX config unchanged for ${host}, but the service did not start — check: launchctl print $OMLX_SVC"
          fi
        else
          mv -f "$OMLX_SETTINGS.tmp" "$OMLX_SETTINGS"
          # KeepAlive only restarts on crashes, not config changes. Stamp only
          # after a restart that worked: swallowing the failure left the new
          # config on disk and every later activation reporting "unchanged",
          # so the change never applied and nothing ever said so.
          if launchctl kickstart -k "$OMLX_SVC" >/dev/null 2>&1; then
            printf '%s' "$MODEL_NOW" > "$MODEL_STAMP"
            echo "✓ oMLX configured for ${host} (hot_cache_max_size=${cfg.cacheSize}) — restarted"
          else
            rm -f "$MODEL_STAMP"
            echo "⚠ oMLX config changed for ${host} but the restart failed — it will retry next activation"
          fi
        fi
      ''))

      # ── Declared models: write the manifest, fetch what is missing.
      # Fetch backgrounded: 17 GB must not block `just deploy`.
      (lib.mkIf cfg.enable (lib.mkAfter ''
        install -o ${user} -m 644 ${modelsManifest} "/Users/${user}/.omlx/models.manifest"
        OMLX_MODELS_SH="/Users/${user}/${vars.paths.toolbox}/bin/omlx-models.sh"
        if OMLX_MODELS="$(sudo -H -u ${user} "$OMLX_MODELS_SH" --check)"; then
          echo "✓ oMLX declared models present"
        else
          printf '%s\n' "$OMLX_MODELS" | grep -v '^extra' || true
          sudo -H -u ${user} /bin/bash -c "nohup '$OMLX_MODELS_SH' >> \"\$HOME/Library/Logs/omlx-models.log\" 2>&1 &"
          echo "⏳ oMLX: fetching the MISSING models in the background (~/Library/Logs/omlx-models.log)"
        fi
      ''))

      # ── Model-variant symlinks for multi-configuration support.
      # Creates e.g. Qwen3.6-35B-A3B-8bit-long-context → Qwen3.6-35B-A3B-8bit so
      # model_settings.json can define separate configs without duplicating weights.
      # See: https://github.com/jundot/omlx/issues/341#issuecomment-4202459307
      (lib.mkAfter ''
        # Models live in ~/Git/toolbox/dot/omlx/.omlx/models (per .stow-local-ignore)
        # and are accessed directly by oMLX via settings.json model_dir.
        MODELS_DIR="/Users/${user}/${vars.paths.toolbox}/dot/omlx/.omlx/models"
        if [ -d "$MODELS_DIR" ]; then
          # Qwen3.6-35B-A3B-8bit-long-context: extended context (1M tokens).
          # Only create if source exists and target doesn't.
          if [ -d "$MODELS_DIR/Qwen3.6-35B-A3B-8bit" ] && [ ! -e "$MODELS_DIR/Qwen3.6-35B-A3B-8bit-long-context" ]; then
            ln -s Qwen3.6-35B-A3B-8bit "$MODELS_DIR/Qwen3.6-35B-A3B-8bit-long-context"
            echo "✓ Created model variant symlink: Qwen3.6-35B-A3B-8bit-long-context"
          fi
        fi
      '')
    ];
  };
}
