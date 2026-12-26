{
  flake.modules.homeManager.xclip = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.xclip.enable {
      home.packages = [pkgs.xclip];
    };
  };

  perSystem = {leafFixture, ...}: {
    frameworkSuites.leaf.xclip = let
      inherit (leafFixture) hm has offPkg;
      homeOn = hm ["xclip"] {};
      onPkg = name: has name homeOn.home.packages;
    in {
      expr = {
        on = onPkg "xclip";
        off = offPkg "xclip";
      };
      expected = {
        off = true;
        on = true;
      };
    };
  };
}
