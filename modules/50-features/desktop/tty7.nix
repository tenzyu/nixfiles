{...}: {
  flake.modules.homeManager.tty7 = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.tty7.enable {
      home.packages = [pkgs.tty7];
    };
  };
}
