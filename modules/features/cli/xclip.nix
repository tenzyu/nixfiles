{
  flake.modules.user.xclip = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.xclip.enable {
      home.packages = [pkgs.xclip];
    };
  };
}
