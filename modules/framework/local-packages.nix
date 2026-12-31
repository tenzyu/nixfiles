{inputs, ...}: let
  localPackages.x86_64-linux = let
    pkgs = inputs.nixpkgs.legacyPackages.x86_64-linux;
    withPackageTest = name: test: package: let
      tests =
        (package.tests or {})
        // {
          nixfiles = import ../../public/lib/package-test.nix {inherit name test package pkgs;};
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
      directory = ../../public/pkgs;
    };
  in
    scope.packages scope;
  overlay = _final: prev:
    localPackages.${prev.stdenv.hostPlatform.system} or {};
in {
  flake.overlays = {
    local-packages = overlay;
    default = overlay;
  };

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
    inherit packages;
    checks = select false;
    patchedChecks = select true;
  };
}
