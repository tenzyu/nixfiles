{inputs, ...}: let
  localPackages.x86_64-linux = let
    pkgs = inputs.nixpkgs.legacyPackages.x86_64-linux;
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
    scope.packages scope;
in {
  flake.overlays.local-packages = _final: prev:
    localPackages.${prev.stdenv.hostPlatform.system} or {};

  perSystem = {
    system,
    lib,
    ...
  }: let
    packages = localPackages.${system} or {};
    tests =
      lib.mapAttrs' (name: package:
        lib.nameValuePair "package-${name}" package.passthru.tests.nixfiles)
      packages;
    select = patched: lib.filterAttrs (_: test: test.patched == patched) tests;
  in {
    options.packageTestSources = lib.mkOption {
      type = lib.types.attrsOf lib.types.path;
      internal = true;
      readOnly = true;
    };
    config = {
      inherit packages;
      packageTestSources = lib.mapAttrs (_: test: test.testSource) tests;
      checks = select false;
      patchedChecks = select true;
    };
  };
}
