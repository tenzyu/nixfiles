{inputs, ...}: {
  flake.modules.nixos.iets = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.iets.enable {
      # Explicit client, not a replacement for nix.package or its daemon.
      environment.systemPackages = [inputs.iets.packages.${pkgs.stdenv.hostPlatform.system}.default];
    };
  };

  perSystem = {leafFixture, ...}: {
    frameworkSuites.leaf.iets = let
      inherit (leafFixture) os has sysOff;
      sysOn = os ["iets"] {};
    in {
      expr = {
        on = has "iets" sysOn.environment.systemPackages;
        off = has "iets" sysOff.environment.systemPackages;
        nixSame = sysOn.nix.package.drvPath == sysOff.nix.package.drvPath;
      };
      expected = {
        nixSame = true;
        off = false;
        on = true;
      };
    };
  };
}
