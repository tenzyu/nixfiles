{...}: {
  flake.modules.homeManager.ark = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.ark.enable {
      home.packages = [pkgs.kdePackages.ark];
    };
  };

  perSystem = {leafFixture, ...}: {
    frameworkSuites.leaf.ark = let
      inherit (leafFixture) hm has offPkg;
      homeOn = hm ["ark"] {};
      onPkg = name: has name homeOn.home.packages;
    in {
      expr = {
        on = onPkg "ark";
        off = offPkg "ark";
      };
      expected = {
        off = true;
        on = true;
      };
    };
  };
}
