# auto-factory worker (docs/hosts.md): what runs need on PATH.
{pkgs, ...}: {
  imports = [../../../modules/home/gridkeep-tools.nix];

  home.packages = with pkgs; [
    pi-coding-agent
    beads
    # Serves the factory's ticket database.
    dolt
    # pi runs sandboxed under it.
    bubblewrap
    netcat-openbsd
    # Bridges the egress proxy into the netless pi jail.
    socat
  ];

  custom.programs.pi = {
    enable = true;
    generateModelsJson = true;
    machine = "bree";
  };
}
