{inputs, ...}: {
  flake.lib.splitcastRuntime = pkgs:
    import ./_splitcast-runtime.nix {
      inherit pkgs;
      defaultPackage = inputs.splitcast.packages.${pkgs.stdenv.hostPlatform.system}.default;
    };

  perSystem = {
    system,
    lib,
    ...
  }: {
    packages =
      lib.optionalAttrs (inputs.splitcast.packages ? ${system})
      (lib.filterAttrs (name: _: name != "default") inputs.splitcast.packages.${system});
  };
}
