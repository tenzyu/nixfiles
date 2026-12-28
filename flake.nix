{
  description = "tenzyu's nixfiles";

  outputs = inputs:
    inputs.flake-parts.lib.mkFlake {inherit inputs;} {
      imports = [inputs.wrappers.flakeModules.wrappers ./modules ./tools/inspection ./tools/operator];
    };

  inputs = {
    wrappers = {
      url = "github:nix-community/nix-wrapper-modules";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    splitcast = {
      url = "github:tenzyu/splitcast/main";
    };
    splitcast-zero = {
      url = "github:tenzyu/splitcast/splitcast-zero-stable";
      flake = false;
    };
    # -- nixpkgs
    nixpkgs-stable.url = "github:nixos/nixpkgs/nixos-26.11";
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    nixpkgs-opencode.url = "github:NixOS/nixpkgs/1c89083e451e891152365b799595cf7790a43325";

    # -- Theme
    # Keep the theme snapshot independent of host nixpkgs updates.
    catppuccin.url = "github:catppuccin/nix/main";

    # -- Nix ecosystems
    # Preserve the upstream build identity for the signed Numtide cache.
    iets.url = "github:numtide/iets/v0.4.1";
    # Reuse the release's native service module; the official static
    # executable is hash-pinned by pkgs/selector4nix.
    selector4nix = {
      url = "github:StarryReverie/selector4nix/v0.11.0";
      flake = false;
    };
    home-manager = {
      url = "github:nix-community/home-manager/master";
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
    # system-manager, nix-darwin, etc

    # -- follows
    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    systems.url = "github:nix-systems/default";
    flake-utils = {
      url = "github:numtide/flake-utils";
      inputs.systems.follows = "systems";
    };
    flake-compat = {
      url = "github:NixOS/flake-compat";
      flake = false;
    };

    # -- Dendritic Pattern
    import-tree.url = "github:vic/import-tree";
    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };

    nix-minecraft = {
      url = "github:Infinidoge/nix-minecraft";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # -- Other Ecosystems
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

    # -- Other flake
    skwir = {
      url = "github:skwir-org/skwir/v0.9.1";
      flake = false; # Home Manager module only; use the release binary.
    };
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
  };
}
