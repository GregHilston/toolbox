# Pinned apart from Greg's: nixos/CLAUDE.md.
{
  autoPatchelfHook,
  fetchurl,
  lib,
  makeBinaryWrapper,
  stdenv,
}: let
  version = "0.1.17";
in
  stdenv.mkDerivation {
    pname = "t3-factory";
    inherit version;
    # A source build needs Electron's toolchain.
    src = fetchurl {
      url = "https://github.com/pingdotgg/t3code/releases/download/v${version}/t3-${version}-linux-x64.tar.gz";
      hash = "sha256-v09ftCfMxE2YD2eIQlL+vI809ZAqwHc0wcrCsrM/My4=";
    };
    nativeBuildInputs = [autoPatchelfHook makeBinaryWrapper];
    buildInputs = [(lib.getLib stdenv.cc.cc)];
    # Optional speech and musl libraries.
    autoPatchelfIgnoreMissingDeps = true;
    # Stripping drops its embedded JavaScript.
    dontStrip = true;
    # Not `t3`: that name is Greg's.
    installPhase = ''
      mkdir -p $out/libexec
      cp -r . $out/libexec/t3
      makeWrapper $out/libexec/t3/t3 $out/bin/t3-factory --set T3CODE_TELEMETRY_ENABLED false
    '';
    meta = {
      platforms = ["x86_64-linux"];
      mainProgram = "t3-factory";
    };
  }
