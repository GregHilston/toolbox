# beads' `bd`, pinned to the version moria runs; not in nixpkgs.
{pkgs, ...}: {
  home.packages = [
    (pkgs.stdenv.mkDerivation {
      pname = "bd";
      version = "1.3.4";
      src = pkgs.fetchurl {
        url = "https://github.com/gastownhall/beads/releases/download/v1.3.4/beads_1.3.4_linux_amd64.tar.gz";
        hash = "sha256-F1wmkEveP/kWjSKC/2tW8XsX9gwi+lrLPazJ+zRlMDo=";
      };
      sourceRoot = ".";
      nativeBuildInputs = [pkgs.autoPatchelfHook];
      buildInputs = [pkgs.stdenv.cc.cc.lib];
      installPhase = "install -Dm755 bd $out/bin/bd";
    })
  ];
}
