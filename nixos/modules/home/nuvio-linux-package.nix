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
    # Player bridge dlopens libmpv; trailers use GStreamer.
    extraPkgs = pkgs:
      with pkgs.gst_all_1; [
        pkgs.mpv-unwrapped
        pkgs.webkitgtk_4_1
        gst-plugins-good
        gst-plugins-bad
        gst-libav
        pkgs.glib-networking
        pkgs.libsoup_3
      ];
    profile = ''
      export GIO_EXTRA_MODULES=/usr/lib/gio/modules
      export GST_PLUGIN_SYSTEM_PATH_1_0=/usr/lib/gstreamer-1.0
    '';
    extraInstallCommands = ''
      install -Dm444 ${contents}/Nuvio.desktop $out/share/applications/nuvio.desktop
      substituteInPlace $out/share/applications/nuvio.desktop --replace-fail "Exec=AppRun" "Exec=$out/bin/${pname}"
      install -Dm444 ${contents}/Nuvio.png $out/share/icons/hicolor/256x256/apps/Nuvio.png
    '';
  }
