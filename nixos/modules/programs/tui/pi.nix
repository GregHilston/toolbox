{
  config,
  lib,
  vars,
  ...
}: let
  cfg = config.custom.programs.pi;

  # A packages entry is either a source string or pi's filtering object form.
  packageSource = pkg:
    if builtins.isString pkg
    then pkg
    else pkg.source;

  npmDir = ../../../../dot/pi/npm;
  npmManifest = builtins.fromJSON (builtins.readFile "${npmDir}/package.json");

  # Sources the manifest lacks, or pins differently.
  unlockedPackages =
    builtins.filter (source: let
      m = builtins.match "npm:(@?[^@]+)(@(.+))?" source;
      name = builtins.elemAt m 0;
      pin = builtins.elemAt m 2;
    in
      m
      == null
      || !(npmManifest.dependencies ? ${name})
      || (pin != null && npmManifest.dependencies.${name} != pin))
    (map packageSource cfg.packages);

  # Shared with bin/otari-ask.py.
  otariModel = (builtins.fromJSON (builtins.readFile ../../../../bin/otari-model.json)).model;

  modelsTemplate = builtins.fromJSON (builtins.readFile ../../../../dot/pi/.pi/agent/models.json.tpl);

  # Models whose 64k window makes the default 16k reserve and 20k keep too big.
  smallWindowModels = lib.concatLists (lib.mapAttrsToList
    (name: p: map (m: "${name}/${m.id}") (builtins.filter (m: m.contextWindow <= 65536) p.models))
    modelsTemplate.providers);

  # Own machine first: gateway-fallback.ts tries them in this order.
  machines = lib.optionals (cfg.machine != null) (lib.unique [cfg.machine "moria" "bree" "dungeon"]);

  # Loopback outlives a Tailscale restart without internet.
  machineProvider = name: let
    p = modelsTemplate.providers.${name};
  in
    p
    // lib.optionalAttrs (name == cfg.machine) {
      baseUrl = builtins.replaceStrings [(builtins.head (builtins.match "http://([0-9.]+):.*" p.baseUrl))] ["127.0.0.1"] p.baseUrl;
    };
in {
  options.custom.programs.pi = {
    enable = lib.mkEnableOption "pi (pi-mono coding agent)";

    defaultModel = lib.mkOption {
      type = lib.types.str;
      default = "local-small";
      description = "Default model: a gateway alias, or an oMLX model id when `gateway` is off.";
    };

    gateway = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Use the home lab's LiteLLM gateway. Off, pi uses only this host's own
        oMLX; pair it with `generateModelsJson`.
      '';
    };

    machine = lib.mkOption {
      type = lib.types.nullOr (lib.types.enum ["moria" "bree" "dungeon"]);
      default = null;
      description = ''
        Which model machine this host is. Set, pi offers moria, bree and dungeon
        directly beside the gateway's aliases, this host first, and falls back
        to them in that order when the gateway is unreachable.
      '';
    };

    # DeepSeek needs NO models.json entry: pi ships it as a built-in provider
    # (docs/providers.md -> DEEPSEEK_API_KEY / `deepseek`), and
    # `pi --list-models deepseek` lists deepseek-v4-pro and deepseek-flash
    # the moment the env var is present. Declaring a `deepseek` provider by hand
    # — as api-docs.deepseek.com still instructs — SHADOWS that catalog and
    # leaves us owning contextWindow/maxTokens/cost forever. Don't.
    #
    # It stays direct beside the gateway's `cloud` alias, which serves
    # Flash only: pi workers run deepseek-flash, and
    # deepseek-preflight.py checks the balance of this very key.
    #
    # The key comes from nixos/secrets/.env (op inject; with-secrets), so this
    # option only decides whether DeepSeek, direct or via the gateway, is
    # offered in the Ctrl+P cycle. On citadel the direct key is not injected
    # at all, which is the real control for that path.
    deepseek = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Offer DeepSeek's models in pi's model picker and Ctrl+P cycle.
        The direct provider needs DEEPSEEK_API_KEY in the environment; the
        gateway's local- models are offered either way.
      '';
    };

    # Mozilla's gateway, via its own pi package. citadel only: the key is work's.
    otari = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Start pi on Otari through @mozilla-ai/pi-otari, with `otariModels` in
        the Ctrl+P cycle. The key is a one-time `/login otari`.
      '';
    };

    otariModels = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = {
        # Takes low, high or max only.
        ${otariModel} = "high";
        "deepseek/deepseek-v4-pro" = "high";
      };
      description = "Otari model ids in the Ctrl+P cycle, each with its starting thinking level.";
    };

    # models.json normally comes from stow + `just secrets`, which injects the
    # gateway key as a literal. A host with no stowed dot/pi declares it here
    # instead, and pi reads the key from the environment at request time.
    generateModelsJson = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Generate ~/.pi/agent/models.json from dot/pi/.pi/agent/models.json.tpl:
        the `litellm` provider, with its key read from $LITELLM_API_KEY
        (nixos/secrets/.env) instead of injected, and the machines when
        `machine` is set. With `gateway` off, only this host's own `omlx`,
        whose key is read from ~/.omlx/settings.json. When false,
        models.json is left to stow + `just secrets`.
      '';
    };

    shellPath = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      description = "Shell for pi's bash tool. Null keeps pi's own choice.";
    };

    onlySkills = lib.mkOption {
      type = lib.types.nullOr (lib.types.listOf lib.types.str);
      default = null;
      description = ''
        Names from ~/.agents/skills that pi offers. Null offers them all, at
        about 150 tokens each in every request.
      '';
    };

    # npm packages pi loads from ~/.pi/agent/npm, installed from the lock in
    # dot/pi/npm (see installPiPackages below). Local extensions live in
    # ~/.pi/agent/extensions/ managed by stow from dot/pi/.
    #
    # Entries are either a plain source string, or pi's object form for
    # filtering what a package loads (docs/packages.md -> "Package Filtering").
    # The object form matters here: on a local model every tool schema and every
    # line of injected system prompt is re-sent on EVERY request, so a package
    # that ships 22 extensions is not free just because we only wanted three.
    packages = lib.mkOption {
      type = lib.types.listOf (lib.types.either lib.types.str (lib.types.attrsOf lib.types.anything));
      default = [
        # Rust-powered frecency-ranked, fuzzy, git-aware file search
        # https://github.com/dmtrKovalenko/fff
        "npm:@ff-labs/pi-fff"

        # Context management, but it ships 22 extensions and we want two.
        # Excluded, and why:
        #   codex-*        OpenAI Codex quota/verbosity features. pi talks to
        #                  the gateway and DeepSeek only: dead weight.
        #   mcp-wrapper    superseded by pi-mcp-adapter below; loading both
        #                  gives two MCP layers.
        #   run-subagent   2,691 tokens/request (four tool schemas plus the
        #                  system-prompt block it adds while they are active),
        #                  and it cannot be made lazy from outside: the suite's
        #                  runtime composition re-applies its baseline tool
        #                  list before every turn, so a setActiveTools() from
        #                  another extension holds for exactly one turn. Only
        #                  pi's own --exclude-tools beats it. Loaded on demand
        #                  by the `pi-subagents` alias in dot/zsh/.zshrc; see
        #                  dot/pi/CLAUDE.md -> "Lazy tools".
        # https://github.com/n-r-w/pi-agent-suite
        {
          source = "npm:pi-agent-suite";
          extensions = [
            "extensions/context-projection/index.ts" # hides stale tool output
            "extensions/custom-compaction/index.ts" # proactive compaction
          ];
        }

        # Directory containment and path/bash permission gates. Replaces moonpi,
        # whose guard skipped `bash` entirely (guards.ts: shouldCheckPath covers
        # read/write/edit/grep/find/ls only) and so caught typos, not damage.
        # https://github.com/gotgenes/pi-packages
        "npm:@gotgenes/pi-permission-system"

        # Read-only /plan mode. Replaces moonpi's plan/act modes and the local
        # plan-mode extension, which had been failing to load since pi renamed
        # its npm scope.
        # https://www.npmjs.com/package/@narumitw/pi-plan-mode
        "npm:@narumitw/pi-plan-mode"

        # Powerline-style footer: model, thinking level, context %, token counts.
        # The most-installed pi status line by a wide margin (23.3k/mo, 394
        # stars) versus @narumitw/pi-statusline at 12.5k/mo.
        #
        # Free under the token budget in dot/pi/CLAUDE.md: it registers no tools
        # and injects no system prompt, so it costs 0 tok/request. It is a UI
        # extension only. Configured under `powerline` in settings.json below.
        #
        # It replaces pi's editor component, not just the footer, so review its
        # Dependabot bumps by hand. Mirrored in hosts/macs/citadel/default.nix,
        # which mkForces this list.
        # https://github.com/nicobailon/pi-powerline-footer
        "npm:pi-powerline-footer"

        # Reddit JSON research tools + a matching skill: compact evidence packs
        # for opinions, bugs, fixes, comparisons. Needs a session cookie —
        # see reddit-research.json below.
        # 1,602 tok/request for 7 tools, so lazy-tools.ts keeps them off until
        # /enable reddit. Installed globally because a project-scoped package
        # fails silently under `pi -p`, which never prompts for project trust.
        # See dot/pi/CLAUDE.md -> "Lazy tools".
        # https://github.com/SaintNerona/pi-reddit-research
        "npm:pi-reddit-research"
      ];
      description = "Pi packages to declare in settings.json";
    };
  };

  config = lib.mkIf cfg.enable {
    # The template stays the one list of gateway models.
    home.file.".pi/agent/models.json" = lib.mkIf cfg.generateModelsJson {
      text = builtins.toJSON {
        providers =
          if cfg.gateway
          then
            {litellm = modelsTemplate.providers.litellm // {apiKey = "$LITELLM_API_KEY";};}
            // lib.genAttrs machines machineProvider
          else {inherit (modelsTemplate.providers) omlx;};
      };
    };

    # pi-reddit-research needs a Reddit session cookie — Reddit has required
    # auth on its .json endpoints since mid-2026. The cookie is NOT declared
    # here: it expires every few days, and `cookieFile` is re-read before every
    # request, so refreshing it means editing one file — no rebuild, no
    # `just secrets`, no restart. This file holds only the pointer, so a
    # read-only /nix/store symlink is the right shape for it.
    home.file.".pi/agent/reddit-research.json" = {
      text = builtins.toJSON {
        cookieFile = "${config.home.homeDirectory}/.config/pi-reddit-research/cookie.txt";
      };
    };

    # AGENTS.md is CLAUDE.md; pi-only extras.
    home.file.".pi/agent/APPEND_SYSTEM.md".source = ../../../../dot/pi/APPEND_SYSTEM.md;

    # Ghostty sends Shift+Enter as Alt+Enter.
    home.file.".pi/agent/keybindings.json" = {
      text = builtins.toJSON {
        "tui.input.newLine" = ["shift+enter" "alt+enter" "ctrl+j"];
        "app.message.followUp" = "ctrl+q";
      };
    };

    home.file.".pi/agent/settings.json" = {
      text = builtins.toJSON (lib.filterAttrs (_: v: v != null) {
        shellPath =
          if cfg.shellPath == null
          then null
          else "${cfg.shellPath}";
        defaultProvider =
          if cfg.otari
          then "otari"
          else if cfg.gateway
          then "litellm"
          else "omlx";
        inherit (cfg) defaultModel;
        lastChangelogVersion = "0.67.6";
        packages = cfg.packages ++ lib.optional cfg.otari "npm:@mozilla-ai/pi-otari";

        # Which models Ctrl+P cycles through. Provider globs, same format as
        # the --models flag. `defaultProvider`/`defaultModel` above still decide
        # what a bare `pi` starts on — this only widens what you can switch TO
        # without restarting.
        # pi-otari's /scoped-models step, declared: this file is read-only.
        enabledModels =
          lib.optionals cfg.otari (map (id: "otari/${id}") (builtins.attrNames cfg.otariModels))
          ++ (
            if cfg.gateway
            then
              map (m: "litellm/${m.id}") (builtins.filter (m: !lib.hasPrefix "cloud" m.id) modelsTemplate.providers.litellm.models)
              ++ lib.concatMap (name: map (m: "${name}/${m.id}") modelsTemplate.providers.${name}.models) machines
              ++ lib.optionals cfg.deepseek ["litellm/cloud" "deepseek/*"]
            else ["omlx/*"] ++ lib.optionals cfg.deepseek ["deepseek/*"]
          );

        defaultThinkingLevel = "off";
        modelThinkingLevels =
          lib.optionalAttrs (cfg.machine != null) {
            "moria/qwen3.8-flash-next-iq3_s" = "medium";
            "moria/Muse-Glimmer-1.5-30B-oQ4e" = "medium";
          }
          # Off miscounts silently: dot/pi/CLAUDE.md.
          // lib.optionalAttrs (!cfg.gateway) (lib.listToAttrs (map (m: lib.nameValuePair "omlx/${m.id}" "medium")
              (builtins.filter (m: m.reasoning or false) modelsTemplate.providers.omlx.models)))
          // lib.optionalAttrs cfg.deepseek ({
              "deepseek/deepseek-flash" = "low";
              "deepseek/deepseek-v4-pro" = "high";
            }
            // lib.optionalAttrs cfg.gateway {"litellm/cloud" = "low";})
          // lib.optionalAttrs cfg.otari (lib.mapAttrs' (id: level: lib.nameValuePair "otari/${id}" level) cfg.otariModels);

        compaction.modelOverrides =
          lib.genAttrs smallWindowModels (_: {
            reserveTokens = 8192;
            keepRecentTokens = 10000;
          })
          // lib.optionalAttrs cfg.otari {
            # Compact near 800k, like DeepSeek's guide.
            "otari/${otariModel}".reserveTokens = 200000;
          };

        # Absolute path: oncall, triage, post-reboot from any cwd.
        skills = let
          agents = "${config.home.homeDirectory}/.agents/skills";
        in
          ["${config.home.homeDirectory}/${vars.paths.homeLab}/.claude/skills"]
          ++ lib.optionals (cfg.onlySkills != null) (["!${agents}/**"] ++ map (name: "+${agents}/${name}") cfg.onlySkills);

        # pi-powerline-footer. This file is a read-only /nix/store symlink, so
        # its `/powerline` and `/vibe` slash commands cannot persist a change —
        # they write back here and fail. Everything it should do is declared.
        #
        # Belt-and-braces, not load-bearing. Vibes are already inert when the
        # key is absent: working-vibes.ts derives `theme` from this setting and
        # every entry point returns early on a null theme, so `workingVibeMode`
        # defaulting to "generate" against `openai-codex/gpt-5.4-mini` never
        # fires on its own. Pinning "off" is what stops a stray `/vibe pirate`
        # in one session from leaving every later session calling a model the
        # gateway does not serve.
        workingVibe = "off";

        powerline = {
          # Glyphs are chosen per terminal, NOT per installed font: icons.ts
          # hasNerdFonts() reads POWERLINE_NERD_FONTS, then GHOSTTY_RESOURCES_DIR,
          # then a TERM_PROGRAM allowlist. So Ghostty gets glyphs (its env var
          # survives into tmux), while rohan's kmscon TTY and any ssh into
          # dungeon get the ASCII fallback — the font being installed there is
          # irrelevant. That degradation is per-host and automatic, which is why
          # nothing here forces it either way.
          preset = "default";
          welcome = false; # no startup splash over the session

          # Deliberately narrower than the ccstatusline layout, which does carry
          # git: context pressure and token counts only. Branch state is in the
          # shell prompt already, and local inference makes `cost` a permanent
          # $0.00.
          #
          # `context_pct` already renders "10k/262k (4.0%)" — used, total and
          # percentage in one segment — so `context_total` alongside it would
          # only repeat the 262k.
          #
          # `shell_mode` and `queue` earn their place despite the trim: both
          # self-hide when empty, and each is the only indicator for a mode this
          # extension can silently put you in — ctrl+shift+b bash mode, and a
          # prompt held back during compaction (which pi-agent-suite's
          # custom-compaction makes a routine event here).
          #
          # All three groups are listed explicitly: a present array replaces
          # that preset group exactly, an omitted one keeps the preset's.
          # `secondary` keeps `extension_statuses`, the generic sink any
          # extension's ctx.ui.setStatus writes to — clearing it would blank
          # future extensions' output too, not just this one's.
          layout = {
            left = ["model" "thinking" "shell_mode" "queue"];
            # Otari bills, so citadel shows it.
            right = ["context_pct" "token_in" "token_out"] ++ lib.optional cfg.otari "cost";
            secondary = ["extension_statuses"];
          };
        };
      });
    };

    assertions = [
      {
        assertion = unlockedPackages == [];
        message = ''
          custom.programs.pi.packages lists npm packages that
          dot/pi/npm/package.json lacks or pins differently:
          ${lib.concatStringsSep ", " unlockedPackages}
          Run `npm install --save-exact <pkg>@<version>` (or without a version)
          in dot/pi/npm and commit both files.
        '';
      }
    ];

    # Installs from committed locks, not `pi install`, which reruns npm every
    # time. The copy in ~/.pi/agent/npm is what pi reads; the store path
    # stamped into node_modules skips `npm ci` until a lock changes. Pi's own
    # startup check then finds every package present.
    home.activation.installPiPackages = lib.hm.dag.entryAfter ["writeBoundary"] ''
      # Home-manager activation runs with a minimal PATH. npm lives in Homebrew
      # on Darwin and the user profile on NixOS, so neither is reachable by
      # default and the `command -v npm` guard below would silently skip the
      # whole block — the same stripped-PATH trap nixos/CLAUDE.md documents.
      export PATH="/opt/homebrew/bin:/run/current-system/sw/bin:$HOME/.nix-profile/bin:$PATH"

      pi_npm_ci() {
        local dir=$1 stamp=$2
        # Extension dirs appear only after stow.
        [ -d "$dir" ] || return 0
        [ "$(cat "$dir/node_modules/.nix-lock" 2>/dev/null)" = "$stamp" ] && return 0
        (cd "$dir" && npm ci --no-audit --no-fund) \
          && echo "$stamp" > "$dir/node_modules/.nix-lock" \
          || echo "WARNING: npm ci failed in $dir"
      }

      if command -v npm &>/dev/null; then
        npm_dir="${config.home.homeDirectory}/.pi/agent/npm"
        mkdir -p "$npm_dir"
        for f in package.json package-lock.json; do
          install -m 644 "${npmDir}/$f" "$npm_dir/$f"
        done
        pi_npm_ci "$npm_dir" "${npmDir}"

        pi_npm_ci "${config.home.homeDirectory}/.pi/agent/extensions/web-fetch" \
          "${../../../../dot/pi/.pi/agent/extensions/web-fetch/package-lock.json}"
        pi_npm_ci "${config.home.homeDirectory}/.pi/agent/extensions/bash-guard" \
          "${../../../../dot/pi/.pi/agent/extensions/bash-guard/package-lock.json}"
        echo "✓ Pi packages installed"
      fi
    '';
  };
}
