{
  config,
  inputs,
  ...
}: let
  localPackages = inputs.nixpkgs.lib.genAttrs config.systems (system:
    if system == "x86_64-linux"
    then let
      pkgs = inputs.nixpkgs.legacyPackages.${system};
      newScope = extra: pkgs.newScope (extra // {inherit inputs;});
      scope = pkgs.lib.filesystem.packagesFromDirectoryRecursive {
        inherit newScope;
        callPackage = newScope {};
        directory = ../../pkgs;
      };
    in
      scope.packages scope
    else {});
in {
  flake.overlays.local-packages = _final: prev:
    if prev.stdenv.hostPlatform.system == "x86_64-linux"
    then localPackages.${prev.stdenv.hostPlatform.system}
    else {};

  perSystem = {
    inputs',
    system,
    lib,
    ...
  }: let
    packages = localPackages.${system};
  in
    {inherit packages;}
    // lib.optionalAttrs (system == "x86_64-linux") (import ../../tests/packages {
      pkgs = inputs'.nixpkgs.legacyPackages;
      inherit packages;
    });
}
