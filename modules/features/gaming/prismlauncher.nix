{
  flake.local.featurePolicies.prismlauncher.unfree = [
    "prismlauncher"
  ];

  flake.modules.homeManager.prismlauncher = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.prismlauncher.enable {
      home.packages = [
        (pkgs.prismlauncher.override {jdks = [pkgs.jdk21 pkgs.jdk25];})
      ];
    };
  };

  perSystem = {leafFixture, ...}: {
    frameworkSuites.leaf.prism = let
      inherit (leafFixture) hm has homeOff homePolicy offPkg;
      homeOn = hm ["prismlauncher"] {};
      onPkg = name: has name homeOn.home.packages;
    in {
      expr = {
        on = onPkg "prismlauncher";
        off = offPkg "prismlauncher";
        permit = homePolicy homeOn "prismlauncher";
        denied = !(homePolicy homeOff "prismlauncher");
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
