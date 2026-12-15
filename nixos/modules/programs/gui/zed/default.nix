# Shared Zed config for NixOS (stylix owns theme and fonts there) and the Macs.
# Settings merge into a writable settings.json (HM default), so Zed can still edit it.
{
  lib,
  pkgs,
  ...
}: {
  programs.zed-editor = {
    enable = true;
    package = lib.mkDefault pkgs.zed-editor;

    # Zed ids; carried over from the VS Code extension list.
    extensions = ["nix" "lua" "dockerfile" "dotenv"];

    userSettings = {
      base_keymap = "VSCode";
      vim_mode = true;
      session.trust_all_worktrees = true;
      telemetry = {
        metrics = false;
        diagnostics = false;
      };
    };

    # bree's Super+S arrives as Ctrl+S; vim insert shows signature help.
    # FluidVoice pastes with Ctrl+V; vim swallows it.
    userKeymaps = lib.optionals pkgs.stdenv.hostPlatform.isLinux [
      {
        context = "vim_mode == insert";
        bindings = {
          ctrl-s = "workspace::Save";
          ctrl-v = "editor::Paste";
        };
      }
    ];
  };

  # nixpkgs names the CLI zeditor; brew already ships zed.
  home.packages = lib.optionals pkgs.stdenv.hostPlatform.isLinux [
    (pkgs.writeShellScriptBin "zed" ''exec zeditor "$@"'')
  ];
}
