{
  description = "Example Python dev environment (direnv + Nix flake)";

  inputs.nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";

  outputs = {nixpkgs, ...}: let
    forAllSystems = f:
      nixpkgs.lib.genAttrs nixpkgs.lib.systems.flakeExposed
      (system: f nixpkgs.legacyPackages.${system});
  in {
    devShells = forAllSystems (pkgs: {
      default = pkgs.mkShell {
        packages = [(pkgs.python3.withPackages (ps: [ps.requests])) pkgs.ruff];
        shellHook = ''echo "python dev shell · $(python --version)"'';
      };
    });
  };
}
