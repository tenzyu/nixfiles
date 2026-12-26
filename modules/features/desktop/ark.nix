{...}: {
  flake.modules.homeManager.ark = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.ark.enable {
      home.packages = [pkgs.kdePackages.ark];
    };
  };
}
