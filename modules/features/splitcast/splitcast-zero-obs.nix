{inputs, ...}: {
  flake.modules.nixos.splitcast-zero-obs = {
    config,
    lib,
    ...
  }: {
    config = lib.mkIf config.local.features.splitcast-zero-obs.enable {
      nixpkgs.overlays = [(import "${inputs.splitcast-zero}/splitcast-zero/nix/overlay.nix")];
    };
  };
  flake.modules.user.splitcast-zero-obs = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.splitcast-zero-obs.enable {
      local.obsStudio.plugins = [
        (pkgs.obs-studio-plugins.splitcast-zero.override {
          obs-studio = config.local.obsStudio.package;
        })
      ];
      home.packages = [pkgs.osu-lazer-capture];
    };
  };

  flake.modules.nixos._home-state = {
    config,
    helpers,
    ...
  }: {
    preservation.preserveAt.splitcast-zero-obs = {
      persistentStoragePath = "/persist";
      users = helpers.mapUsersWithFeature "splitcast-zero-obs" config (_: _: {
        directories = [".local/share/splitcast-zero"];
      });
    };
  };
}
