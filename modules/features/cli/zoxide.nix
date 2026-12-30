{self, ...}: {
  perSystem = {pkgs, ...}: {packages.zoxide = pkgs.zoxide;};
  flake.modules.homeManager.zoxide = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.zoxide.enable {
      programs.zoxide = {
        enable = true;
        package = lib.mkDefault self.packages.${pkgs.stdenv.hostPlatform.system}.zoxide;
      };
    };
  };

  flake.modules.nixos._home-state = {
    config,
    helpers,
    ...
  }: {
    preservation.preserveAt.zoxide = {
      persistentStoragePath = "/persist";
      users = helpers.mapUsersWithFeature "zoxide" config (_: _: {
        directories = [".local/share/zoxide"];
      });
    };
  };
}
