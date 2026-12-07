{
  appimageTools,
  fetchurl,
}: let
  pname = "fluidvoice-linux";
  version = "0.0.19";
in
  appimageTools.wrapType2 {
    inherit pname version;
    src = fetchurl {
      url = "https://github.com/altic-dev/FluidVoice-Desktop/releases/download/linux-v${version}/FluidVoice_${version}_linux_x64.AppImage";
      sha256 = "1z77alqlb5c5nhs0rrzg76wv1ymyl1s3r2glnzhiip2fyx3faj69";
    };
  }
