{
  flake.modules.homeManager.packages-common = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.packages-common.enable {
      home.packages = with pkgs; [
        bat
        bitwarden-cli
        dust
        eza
        fd
        glow
        ripgrep
        tealdeer
        xdg-ninja

        unzip
        python3
        coreutils
        gnutar
        usbutils
      ];
    };
  };

  flake.modules.nixos._home-state = {
    config,
    helpers,
    ...
  }: {
    preservation.preserveAt.packages-common = {
      persistentStoragePath = "/persist";
      users = helpers.mapUsersWithFeature "packages-common" config (_: _: {
        directories = [".config/Bitwarden CLI"];
      });
    };
  };
}
