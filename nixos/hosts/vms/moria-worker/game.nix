# What proving and drawing a game needs.
{
  inputs,
  pkgs,
  ...
}: let
  inherit (inputs.nixpkgs.legacyPackages.x86_64-linux) glibc;
in {
  boot.binfmt = {
    # x86_64 game exports get a test start.
    emulatedSystems = ["x86_64-linux"];
    # Nix here must not offer x86 builds.
    addEmulatedSystemsToNixSandbox = false;
    # Sandboxes hide /run, where qemu is linked.
    registrations.x86_64-linux.fixBinary = true;
  };
  # The loader those binaries ask for.
  systemd.tmpfiles.rules = ["L+ /lib64/ld-linux-x86-64.so.2 - - - - ${glibc}/lib/ld-linux-x86-64.so.2"];

  # For art sheets.
  environment.systemPackages = [pkgs.imagemagick];
}
