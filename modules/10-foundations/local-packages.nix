{inputs, ...}: {
  perSystem = {
    config,
    system,
    lib,
    ...
  }: let
    pkgs = inputs.nixpkgs-unstable.legacyPackages.${system};
  in {
    packages = lib.optionalAttrs (system == "x86_64-linux") (
      pkgs.lib.filesystem.packagesFromDirectoryRecursive {
        callPackage = pkgs.newScope {
          aviaryUpstream = inputs.aviary.packages.${system}.default;
        };
        directory = ../../pkgs;
      }
    );
    checks = lib.optionalAttrs (system == "x86_64-linux") (
      import ../../tests/packages {
        inherit pkgs;
        inherit (config) packages;
      }
    );
  };
}
