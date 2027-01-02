{inputs, ...}: let
  localPackages.x86_64-linux = let
    pkgs = inputs.nixpkgs.legacyPackages.x86_64-linux;
    withPackageTest = name: test: package: let
      tests =
        (package.tests or {})
        // {
          nixfiles = import ./_package-test.nix {inherit name test package pkgs;};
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
    pkgs.lib.mapAttrs (name: package:
      if package ? passthru.tests.nixfiles
      then package
      else withPackageTest name (../../public/pkgs + "/${name}/test.nix") package)
    (scope.packages scope);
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
    relayChecks =
      lib.mapAttrs' (name: _:
        lib.nameValuePair "package-${name}" {
          tier = "t3";
          paths = ["public/pkgs/${name}/" "public/lib/" "modules/framework/local-packages.nix" "modules/framework/_package-test.nix"];
        })
      packages;
    checks = select false;
    patchedChecks = select true;
  };
}
