{...}: {
  flake.modules.nixos.fileman = {
    config,
    lib,
    ...
  }: {
    config = lib.mkIf config.local.features.fileman.enable {
      services.gvfs.enable = true;
      xdg.mime.enable = true;
      xdg.menus.enable = true;
    };
  };

  flake.modules.homeManager.fileman = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.fileman.enable {
      home.packages = [pkgs.fileman];
      xdg.mimeApps = {
        enable = true;
        defaultApplications."inode/directory" = ["dev.fileman.Files.desktop"];
      };
    };
  };
}
