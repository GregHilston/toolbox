# auto-factory worker (docs/hosts.md): what runs need on PATH.
{pkgs, ...}: {
  imports = [../../../modules/home/gridkeep-tools.nix];

  home.packages = with pkgs; [
    pi-coding-agent
    beads
    # Hosts the factory's ticket database; flake.lock pins it.
    dolt
    # pi runs sandboxed under it.
    bubblewrap
    netcat-openbsd
  ];

  custom.programs.pi = {
    enable = true;
    generateModelsJson = true;
  };
}
