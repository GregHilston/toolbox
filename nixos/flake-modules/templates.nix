# `nix flake init -t <this flake>#python` copies examples/python-devshell.
{inputs, ...}: let
  shellOf = path: system: ((import path).outputs {inherit (inputs) nixpkgs;}).devShells.${system}.default;
in {
  flake.templates = {
    python = {
      path = ../examples/python-devshell;
      description = "Python 3 dev shell (direnv + flake)";
    };
    typescript = {
      path = ../examples/typescript-devshell;
      description = "Node.js + TypeScript dev shell (direnv + flake)";
    };
  };

  # Builds each template shell so `nix flake check` catches rot.
  perSystem = {system, ...}: {
    checks = {
      template-python = shellOf ../examples/python-devshell/flake.nix system;
      template-typescript = shellOf ../examples/typescript-devshell/flake.nix system;
    };
  };
}
