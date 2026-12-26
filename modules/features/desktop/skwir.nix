{
  inputs,
  self,
  ...
}: {
  flake.modules.homeManager.skwir = {
    config,
    lib,
    pkgs,
    ...
  }: let
    cfg = config.programs.skwir;
    package = pkgs.skwir.override {
      fileChooser = cfg.fileChooser.enable;
      inherit (cfg) defaultFileManager;
    };
  in {
    imports = [(import "${inputs.skwir}/tools/package/nix/home-manager.nix" {packages = {};})];
    config = lib.mkIf config.local.features.skwir.enable {
      programs.skwir = {
        enable = true;
        package = lib.mkDefault package;
        fileChooser.enable = lib.mkDefault false;
        defaultFileManager = lib.mkDefault false;
        checkSettings = lib.mkDefault true;
      };
    };
  };
  perSystem = {
    lib,
    system,
    ...
  }: let
    primary = self.nixosConfigurations.neko5.config;
    hm = primary.home-manager.users.tenzyu;
    package = import ../../../tests/desktop/selected-package.nix {
      inherit lib;
      home = hm;
    };
  in {
    hostContracts = lib.optionalAttrs (system == "x86_64-linux") {
      skwir-integration =
        hm.programs.skwir.enable
        && !hm.programs.skwir.fileChooser.enable
        && !hm.programs.skwir.defaultFileManager
        && hm.programs.skwir.checkSettings
        && (let
          lock = builtins.fromJSON (builtins.readFile ../../../flake.lock);
          source = lock.nodes.${lock.nodes.${lock.root}.inputs.skwir};
        in
          source.original.ref == "v${(package "skwir").version}" && source.flake == false)
        && !(hm.xdg.dataFile ? "xdg-desktop-portal/portals/skwir.portal")
        && !(hm.xdg.dataFile ? "dbus-1/services/org.freedesktop.impl.portal.desktop.skwir.service");
    };
  };

  flake.modules.nixos._home-state = {
    config,
    helpers,
    ...
  }: {
    preservation.preserveAt.skwir = {
      persistentStoragePath = "/persist";
      users = helpers.mapUsersWithFeature "skwir" config (_: _: {
        directories = [".config/skwir" ".local/state/skwir"];
      });
    };
  };
}
