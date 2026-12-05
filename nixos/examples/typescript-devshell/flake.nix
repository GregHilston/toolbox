{
  description = "Example TypeScript dev environment (direnv + Nix flake)";

  inputs.nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";

  outputs = {nixpkgs, ...}: let
    forAllSystems = f:
      nixpkgs.lib.genAttrs nixpkgs.lib.systems.flakeExposed
      (system: f nixpkgs.legacyPackages.${system});
  in {
    devShells = forAllSystems (pkgs: {
      default = pkgs.mkShell {
        packages = with pkgs; [nodejs_22 typescript];
        shellHook = ''echo "typescript dev shell · node $(node --version)"'';
      };
    });
  };
}
