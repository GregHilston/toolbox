# Bump: change `version`, then run `nix-prefetch-url` on the AppImage URL (or copy the
# digest from `gh release view -R NuvioMedia/NuvioDesktop`) and update `hash`.
{
  appimageTools,
  fetchurl,
}: let
  pname = "nuvio";
  version = "0.1.42-alpha";
  src = fetchurl {
    url = "https://github.com/NuvioMedia/NuvioDesktop/releases/download/${version}/Nuvio-Linux-x86_64-${version}.AppImage";
    hash = "sha256-N2JDYmH0gPHEfLc9aKyu+ClQwO4iqOn/prDVlw9q4PQ=";
  };
  contents = appimageTools.extract {inherit pname version src;};
in
  appimageTools.wrapType2 {
    inherit pname version src;
    extraInstallCommands = ''
      install -Dm444 ${contents}/Nuvio.desktop $out/share/applications/nuvio.desktop
      substituteInPlace $out/share/applications/nuvio.desktop --replace-fail "Exec=AppRun" "Exec=$out/bin/${pname}"
      install -Dm444 ${contents}/Nuvio.png $out/share/icons/hicolor/256x256/apps/Nuvio.png
    '';
  }
