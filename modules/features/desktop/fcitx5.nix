{lib, ...}: {
  flake.modules.nixos.fcitx5 = {
    config,
    pkgs,
    lib,
    ...
  }: {
    config = lib.mkIf config.local.features.fcitx5.enable {
      i18n.inputMethod = {
        enable = lib.mkDefault true;
        type = lib.mkDefault "fcitx5";
        fcitx5.waylandFrontend = lib.mkDefault true;
        fcitx5.addons = [
          pkgs.fcitx5-mozc-ut
          pkgs.karukan
        ];
      };
    };
  };

  flake.modules.nixos._home-state = {
    config,
    lib,
    ...
  }: {
    preservation.preserveAt.fcitx5 = lib.mkIf (config.i18n.inputMethod.enable && config.i18n.inputMethod.type == "fcitx5") {
      persistentStoragePath = "/persist";
      users = lib.mapAttrs (_: _: {directories = [".config/fcitx5" ".config/mozc" ".local/share/fcitx5"];}) config.home-manager.users;
    };
  };
}
