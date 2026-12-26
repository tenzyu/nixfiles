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

  flake.modules.nixos._home-state = {
    config,
    helpers,
    ...
  }: {
    preservation.preserveAt.prismlauncher = {
      persistentStoragePath = "/persist";
      users = helpers.mapUsersWithFeature "prismlauncher" config (_: _: {
        directories = [".local/share/PrismLauncher"];
      });
    };
  };
}
