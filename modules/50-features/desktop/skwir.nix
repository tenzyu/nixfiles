{inputs, ...}: {
  flake.modules.homeManager.skwir = {
    config,
    lib,
    pkgs,
    ...
  }: let
    cfg = config.programs.skwir;
    package = import ../../../lib/skwir-package.nix {
      pkgs = inputs.nixpkgs-unstable.legacyPackages.${pkgs.stdenv.hostPlatform.system};
      upstream = inputs.skwir.packages.${pkgs.stdenv.hostPlatform.system}.minimal;
      fileChooser = cfg.fileChooser.enable;
      inherit (cfg) defaultFileManager;
    };
  in {
    imports = [inputs.skwir.homeManagerModules.default];
    config = lib.mkIf config.local.features.skwir.enable {
      programs.skwir = {
        enable = true;
        package = lib.mkDefault package;
        fileChooser.enable = lib.mkDefault false;
        defaultFileManager = lib.mkDefault false;
        checkSettings = lib.mkDefault true;
      };
    };
  };
}
