{
  stdenvNoCC,
  fetchzip,
}:
stdenvNoCC.mkDerivation {
  pname = "krohnkite";
  version = "0.9.11.1";

  src = fetchzip {
    url = "https://codeberg.org/anametologin/Krohnkite/releases/download/0.9.11.1/krohnkite.kwinscript";
    extension = "zip";
    stripRoot = false;
    hash = "sha256-ZnXIjCRc2V5ae/AUH20Nlim/N736SSoO552Al7krC8k=";
  };

  installPhase = "cp -r . $out";
}
