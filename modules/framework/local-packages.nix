{
  config,
  inputs,
  ...
}: let
  localPackages = inputs.nixpkgs.lib.genAttrs config.systems (system:
    if system == "x86_64-linux"
    then let
      pkgs = inputs.nixpkgs.legacyPackages.${system};
      withPackageTest = name: test: package: let
        tests =
          (package.tests or {})
          // {
            nixfiles = import ../../tests/packages {inherit name test package pkgs;};
          };
      in
        package
        // {
          inherit tests;
          passthru = (package.passthru or {}) // {inherit tests;};
        };
      newScope = extra: pkgs.newScope (extra // {inherit inputs withPackageTest;});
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
    system,
    lib,
    ...
  }: let
    packages = localPackages.${system};
    tests =
      lib.mapAttrs' (name: package:
        lib.nameValuePair "package-${name}" package.passthru.tests.nixfiles)
      packages;
    select = patched: lib.filterAttrs (_: test: test.patched == patched) tests;
  in
    {inherit packages;}
    // lib.optionalAttrs (system == "x86_64-linux") {
      checks = select false;
      patchedChecks = select true;
    };
}
