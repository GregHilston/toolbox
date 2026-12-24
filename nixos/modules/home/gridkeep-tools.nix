# Home-manager module: what a gridkeep orchestrator host needs on PATH, and
# pi's stowed config. Replaces the hand-made ~/lptools on foundation.
{
  lib,
  pkgs,
  vars,
  ...
}: let
  inherit (pkgs.stdenv.hostPlatform) system;
  # Prebuilt: 0.27.0's Cargo.lock names an unfetchable git dep.
  gdscript-formatter = pkgs.stdenv.mkDerivation rec {
    pname = "gdscript-formatter";
    version = "0.27.0";
    src = pkgs.fetchurl {
      url = "https://github.com/GDQuest/GDScript-formatter/releases/download/${version}/gdscript-formatter-${version}-linux-${pkgs.stdenv.hostPlatform.parsed.cpu.name}.zip";
      hash =
        {
          x86_64-linux = "sha256-Vsi3VmtrpuuHOBVsoTsuk8JIm2ahWuYHCuoDIdN6UyM=";
          aarch64-linux = "sha256-tAD89xRXFdCGiite8Fu5nYbTI5UmTAwjnIgmrJeaxbk=";
        }.${
          system
        };
    };
    nativeBuildInputs = [pkgs.unzip pkgs.autoPatchelfHook];
    buildInputs = [pkgs.stdenv.cc.cc.lib];
    unpackPhase = "unzip $src";
    installPhase = "install -Dm755 gdscript-formatter* $out/bin/gdscript-formatter";
    meta.platforms = ["x86_64-linux" "aarch64-linux"];
  };

  # loser-picks' toolchain check wants this exact version.
  gitCliff = pkgs.stdenv.mkDerivation {
    pname = "git-cliff";
    version = "2.13.1";
    src = pkgs.fetchurl {
      url = "https://github.com/orhun/git-cliff/releases/download/v2.13.1/git-cliff-2.13.1-${pkgs.stdenv.hostPlatform.parsed.cpu.name}-unknown-linux-gnu.tar.gz";
      hash =
        {
          x86_64-linux = "sha256-mhJj8k5ZovUIx7PTKDyd6pSov2l/ltvBjMeDysYoRUY=";
          aarch64-linux = "sha256-lhm38MWEIp+KIzHBkFr+iL2Ti9yRApJsIHODakLwJFU=";
        }.${
          system
        };
    };
    nativeBuildInputs = [pkgs.autoPatchelfHook];
    buildInputs = [pkgs.stdenv.cc.cc.lib];
    installPhase = "install -Dm755 git-cliff $out/bin/git-cliff";
  };
in {
  # Gridkeep's gate pins gdscript-formatter 0.27.0 exactly.
  # nixpkgs' godot is patched with the X11, GL and audio libraries the
  # screenshot harness loads, so no LD_LIBRARY_PATH wrapper is needed.
  imports = [./godot.nix];
  home.packages = with pkgs; [
    gdscript-formatter
    gdtoolkit_4 # gdlint, gdformat
    sqlite
    gitCliff
  ];

  # Like moria: stow dot/pi (extensions, prompts, permission policy). The
  # generated models.json is ignored: home-manager writes it. Must
  # run before installPiPackages, which npm-installs the stowed extensions.
  home.activation.stowPi = lib.hm.dag.entryBetween ["installPiPackages"] ["writeBoundary"] ''
    DOTFILES="$HOME/${vars.paths.toolbox}/dot"
    if [ -d "$DOTFILES/pi" ]; then
      cd "$DOTFILES"
      # --no-folding: pi writes sessions and logs under ~/.pi.
      ${pkgs.stow}/bin/stow -v --no-folding -t "$HOME" \
        --ignore='/models\.json$' pi 2>&1 \
        || echo "stow: conflict for pi: remove the hand-made link it names, then re-run home-manager"
    fi
  '';
}
