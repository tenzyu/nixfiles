{
  description = "tenzyu's nixfiles";

  outputs = inputs:
    inputs.flake-parts.lib.mkFlake {inherit inputs;} {
      imports = [
        inputs.wrappers.flakeModules.wrappers
        ./modules
        ./operations/inspection
        ./operations/system
        ./operations/cache-delivery
        ./operations/ci-selection
        ./operations/kernel/recipes.nix
        ./operations/desktop/checks.nix
      ];
    };

  inputs = {
    nixpkgs.url = "https://channels.nixos.org/nixos-unstable/nixexprs.tar.zst";
    nixpkgs-stable.url = "https://channels.nixos.org/nixos-26.11/nixexprs.tar.zst";
    nixpkgs-opencode.url = "https://releases.nixos.org/nixos/unstable/nixos-26.11pre1105037.1c89083e451e/nixexprs.tar.zst";

    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };
    import-tree.url = "github:vic/import-tree";
    systems.url = "github:nix-systems/default";
    flake-utils = {
      url = "github:numtide/flake-utils";
      inputs.systems.follows = "systems";
    };
    flake-compat = {
      url = "github:NixOS/flake-compat";
      flake = false;
    };
    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    home-manager = {
      url = "github:nix-community/home-manager/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    wrappers = {
      url = "github:nix-community/nix-wrapper-modules";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    preservation.url = "github:nix-community/preservation";
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixos-wsl = {
      url = "github:nix-community/NixOS-WSL";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-compat.follows = "flake-compat";
    };
    nixgl = {
      url = "github:nix-community/nixGL";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-utils.follows = "flake-utils";
    };
    # Preserve the upstream build identity for the signed Numtide cache.
    iets.url = "github:numtide/iets/v0.4.1";

    # Keep the theme snapshot independent of host nixpkgs updates.
    catppuccin.url = "github:catppuccin/nix/main";

    llm-agents = {
      url = "github:numtide/llm-agents.nix";
      # Keep upstream's nixpkgs lock for its signed cache and tested toolchain.
      # Following our unstable can select an incompatible Zig for herdr.
      inputs.systems.follows = "systems";
      inputs.flake-parts.follows = "flake-parts";
    };
    lazyvim = {
      url = "github:pfassina/lazyvim-nix";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-utils.follows = "flake-utils";
    };
    nix-minecraft = {
      url = "github:Infinidoge/nix-minecraft";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.systems.follows = "systems";
      inputs.flake-compat.follows = "flake-compat";
    };
    osu-lazer = {
      url = "github:repinek/osu-lazer-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    onair = {
      url = "github:hiraginoyuki/onair";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    proton-rtsp-wayland-ge = {
      url = "github:Go08er/Proton-RTSP-Wayland-GE/v11.1.0-beta.2";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    splitcast.url = "github:tenzyu/splitcast/main";

    splitcast-zero = {
      url = "github:tenzyu/splitcast/splitcast-zero-stable";
      flake = false;
    };
    selector4nix = {
      url = "github:StarryReverie/selector4nix/v0.11.0";
      flake = false;
    };
    skwir = {
      url = "github:skwir-org/skwir/v0.11.0";
      flake = false;
    };
  };
}
