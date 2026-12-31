{
  description = "ghilston's Nix Config";

  inputs = {
    # Nixpkgs
    nixpkgs.url = "https://channels.nixos.org/nixos-unstable/nixexprs.tar.zst";
    # llama.cpp only: Qwen4 needs llama.cpp >= 1.1.1 (2026-12-04), which
    # reached master before nixos-unstable. Drop once nixpkgs catches up.
    nixpkgs-llama.url = "github:nixos/nixpkgs/master";
    nixos-wsl.url = "github:nix-community/NixOS-WSL/main";
    nixos-hardware.url = "github:NixOS/nixos-hardware/master";
    # Use the full default set (includes Darwin)
    systems.url = "github:nix-systems/default";

    # Flake structure + dev tooling
    flake-parts.url = "github:hercules-ci/flake-parts";
    flake-parts.inputs.nixpkgs-lib.follows = "nixpkgs";
    treefmt-nix.url = "github:numtide/treefmt-nix";
    treefmt-nix.inputs.nixpkgs.follows = "nixpkgs";
    git-hooks.url = "github:cachix/git-hooks.nix";
    git-hooks.inputs.nixpkgs.follows = "nixpkgs";

    # Home manager
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    plasma-manager = {
      url = "github:nix-community/plasma-manager";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };
    # Secure Boot for bree; tracks a release tag.
    lanzaboote = {
      url = "github:nix-community/lanzaboote/v1.2.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    stylix.url = "github:danth/stylix";
    stylix.inputs.nixpkgs.follows = "nixpkgs";
    nur.url = "github:nix-community/NUR";
    nix-index-database.url = "github:nix-community/nix-index-database";
    nix-index-database.inputs.nixpkgs.follows = "nixpkgs";
    nix-vscode-extensions.url = "github:nix-community/nix-vscode-extensions";
    # Repackages Anthropic's official Linux .deb.
    claude-desktop.url = "github:aaddrick/claude-desktop-debian";
    claude-desktop.inputs.nixpkgs.follows = "nixpkgs";

    # Claude Code for NixOS. No nixpkgs follows: keeps numtide cache hits.
    llm-agents.url = "github:numtide/llm-agents.nix";

    # crit: browser review of agent plans and diffs (not in nixpkgs)
    crit.url = "github:tomasz-tomczyk/crit";
    crit.inputs.nixpkgs.follows = "nixpkgs";

    # Noctalia runs plugins; pinned, not self-updating.
    noctalia-plugins.url = "github:noctalia-dev/official-plugins";
    noctalia-plugins.flake = false;

    # Non-blocking direnv shell hook (Home Manager module).
    direnv-instant.url = "github:Mic92/direnv-instant";
    direnv-instant.inputs.nixpkgs.follows = "nixpkgs";

    # nix-darwin for macOS support
    darwin.url = "github:LnL7/nix-darwin";
    darwin.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs = inputs:
    inputs.flake-parts.lib.mkFlake {inherit inputs;} {
      # Systems the per-system outputs (formatter, checks, devShells) are built for.
      systems = import inputs.systems;

      imports = [
        inputs.treefmt-nix.flakeModule
        inputs.git-hooks.flakeModule
        ./flake-modules/hosts.nix
        ./flake-modules/treefmt.nix
        ./flake-modules/dev.nix
        ./flake-modules/templates.nix
      ];
    };
}
