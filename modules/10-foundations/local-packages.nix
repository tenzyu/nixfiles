{withSystem, inputs, ...}: let
  localPackages = {
    inputs',
    system,
    ...
  }:
    if system == "x86_64-linux"
    then let
      pkgs = inputs'.nixpkgs.legacyPackages;
    in
      pkgs.lib.filesystem.packagesFromDirectoryRecursive {
        callPackage = pkgs.newScope {inherit inputs;};
        directory = ../../pkgs;
      }
    else {};
in {
  flake.overlays.local-packages = _final: prev:
    if prev.stdenv.hostPlatform.system == "x86_64-linux"
    then withSystem prev.stdenv.hostPlatform.system localPackages
    else {};

  perSystem = {
    config,
    inputs',
    system,
    lib,
    ...
  }: {
    packages = localPackages {inherit inputs' system;};
    checks = lib.optionalAttrs (system == "x86_64-linux") (
      import ../../tests/packages {
        pkgs = inputs'.nixpkgs.legacyPackages;
        inherit (config) packages;
      }
    );
  };
}
