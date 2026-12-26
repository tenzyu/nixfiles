{
  flake.local.featurePolicies.obsidian.unfree = [
    "obsidian"
  ];

  flake.modules.homeManager.obsidian = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.obsidian.enable {
      home.packages = [pkgs.obsidian];
    };
  };

  perSystem = {leafFixture, ...}: {
    frameworkSuites.leaf.obsidian = let
      inherit (leafFixture) hm has homeOff homePolicy offPkg;
      homeOn = hm ["obsidian"] {};
      onPkg = name: has name homeOn.home.packages;
    in {
      expr = {
        on = onPkg "obsidian";
        off = offPkg "obsidian";
        permit = homePolicy homeOn "obsidian";
        denied = !(homePolicy homeOff "obsidian");
      };
      expected = {
        denied = true;
        off = true;
        on = true;
        permit = true;
      };
    };
  };
}
