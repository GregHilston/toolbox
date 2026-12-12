{
  stdenvNoCC,
  fetchurl,
  _7zz,
}:
stdenvNoCC.mkDerivation rec {
  pname = "nuvio";
  version = "0.1.42-alpha";
  src = fetchurl {
    url = "https://github.com/NuvioMedia/NuvioDesktop/releases/download/${version}/Nuvio-macOS-arm64-${version}.dmg";
    hash = "sha256-+Pw+aEvMLC+wMiiyG/eXAUOlD4DJ/R316pAmSxUI6F8=";
  };
  nativeBuildInputs = [_7zz];
  sourceRoot = ".";
  unpackPhase = "7zz x -snld -y $src -o. >/dev/null";
  installPhase = ''
    mkdir -p $out/Applications
    cp -R Nuvio/Nuvio.app $out/Applications/
  '';
  # Fixup would break the signature.
  dontFixup = true;
  meta.platforms = ["aarch64-darwin"];
}
