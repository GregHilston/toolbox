{
  appimageTools,
  fetchurl,
}: let
  pname = "fluidvoice-linux";
  version = "0.0.19";
  src = fetchurl {
    url = "https://github.com/altic-dev/FluidVoice-Desktop/releases/download/linux-v${version}/FluidVoice_${version}_linux_x64.AppImage";
    sha256 = "1z77alqlb5c5nhs0rrzg76wv1ymyl1s3r2glnzhiip2fyx3faj69";
  };
  contents = appimageTools.extract {inherit pname version src;};
in
  appimageTools.wrapType2 {
    inherit pname version src;
    # The app's own entry is named after its app id.
    extraInstallCommands = ''
      install -Dm444 ${contents}/FluidVoice.desktop $out/share/applications/com.altic.fluidvoice.linux.desktop
      substituteInPlace $out/share/applications/com.altic.fluidvoice.linux.desktop --replace-fail "Exec=fluidvoice" "Exec=$out/bin/${pname}"
      install -Dm444 ${contents}/usr/share/icons/hicolor/256x256/apps/fluidvoice.png $out/share/icons/hicolor/256x256/apps/fluidvoice.png
    '';
  }
