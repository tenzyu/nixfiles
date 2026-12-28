{self, ...}: {
  perSystem = {pkgs, ...}: {
    packages = {inherit (pkgs) bat eza ripgrep tealdeer;};
  };

  flake.modules.homeManager.packages-common = {
    config,
    lib,
    pkgs,
    ...
  }: let
    apps = self.packages.${pkgs.stdenv.hostPlatform.system};
  in {
    config = lib.mkIf config.local.features.packages-common.enable {
      home.packages = with pkgs; [
        apps.bat
        bitwarden-cli
        dust
        apps.eza
        fd
        glow
        apps.ripgrep
        apps.tealdeer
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
