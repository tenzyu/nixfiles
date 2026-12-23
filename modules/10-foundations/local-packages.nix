{
  withSystem,
  inputs,
  ...
}: let
  localPackages = {
    inputs',
    system,
    ...
  }:
    if system == "x86_64-linux"
    then let
      pkgs = inputs'.nixpkgs.legacyPackages;
      newScope = extra: pkgs.newScope (extra // {inherit inputs;});
      scope = pkgs.lib.filesystem.packagesFromDirectoryRecursive {
        inherit newScope;
        callPackage = newScope {};
        directory = ../../pkgs;
      };
    in
      scope.packages scope
    else {};
in {
  flake.overlays.local-packages = _final: prev:
    if prev.stdenv.hostPlatform.system == "x86_64-linux"
    then withSystem prev.stdenv.hostPlatform.system localPackages
    else {};

  perSystem = {
    inputs',
    system,
    lib,
    ...
  }: let
    packages = localPackages {inherit inputs' system;};
  in {
    inherit packages;
    checks = lib.optionalAttrs (system == "x86_64-linux") (
      import ../../tests/packages {
        pkgs = inputs'.nixpkgs.legacyPackages;
        inherit packages;
      }
    );
  };
}
