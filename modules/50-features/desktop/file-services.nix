{...}: {
  flake.modules.nixos.file-services = {
    config,
    lib,
    ...
  }: {
    config = lib.mkIf config.local.features.file-services.enable {
      services.gvfs.enable = lib.mkDefault true;
      xdg.mime.enable = true;
      xdg.menus.enable = true;
    };
  };

  flake.modules.homeManager.file-services = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.file-services.enable {
      xdg.mime.enable = true;
      # The generic xdg-mime backend (e.g. Jay) otherwise falls back to
      # libmagic, which sees ZIP-based application formats as ZIP.
      home.packages = [pkgs.xdg-utils pkgs.perlPackages.FileMimeInfo];
    };
  };
}
