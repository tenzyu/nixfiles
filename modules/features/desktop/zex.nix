{...}: {
  flake.modules.homeManager.zex = {
    config,
    lib,
    pkgs,
    ...
  }: {
    options.local.zex.defaultFileManager = lib.mkEnableOption "Zex as the default directory handler";

    config = lib.mkIf config.local.features.zex.enable {
      home.packages = [pkgs.zex];
      xdg.mimeApps = lib.mkIf config.local.zex.defaultFileManager {
        enable = true;
        defaultApplications."inode/directory" = ["zex.desktop"];
      };
    };
  };
}
