# /etc layer: Codex rewrites ~/.codex/config.toml itself.
{
  config,
  inputs,
  lib,
  pkgs,
  vars,
  ...
}: let
  cfg = config.custom.codex;
  home = config.users.users.${vars.user.name}.home;
  toml = pkgs.formats.toml {};

  # Codex shares Claude's PreToolUse contract.
  claudeSettings = builtins.fromJSON (builtins.readFile ../../claude/settings.json);
  # rtk: untested with Codex.
  guards =
    lib.filter (h: !(lib.hasPrefix "rtk " h.command))
    (lib.concatMap (g: g.hooks) (lib.filter (g: g.matcher or "" == "Bash") claudeSettings.hooks.PreToolUse));
in {
  options.custom.codex.enable = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = "Install Codex with the shared guards and CLAUDE.md.";
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.codex];

    environment.etc."codex/config.toml".source = toml.generate "codex-config.toml" {
      check_for_update_on_startup = false;
      project_doc_fallback_filenames = ["CLAUDE.md"];
    };

    # Managed hooks skip /hooks trust review.
    environment.etc."codex/requirements.toml".source = toml.generate "codex-requirements.toml" {
      features.hooks = true;
      hooks.PreToolUse = [
        {
          matcher = "^Bash$";
          hooks =
            map (h: {
              type = "command";
              command = lib.replaceStrings ["~/.claude/"] ["${home}/${vars.paths.toolbox}/claude/"] h.command;
            })
            guards;
        }
      ];
    };

    home-manager.users.${vars.user.name} = {config, ...}: {
      home.file.".codex/AGENTS.md".source =
        config.lib.file.mkOutOfStoreSymlink "${home}/${vars.paths.toolbox}/claude/CLAUDE.md";
    };
  };
}
