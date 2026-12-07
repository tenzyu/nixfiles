{...}: {
  flake.modules.homeManager.quiet-md = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.quiet-md.enable {
      home.packages = [pkgs.quiet-md];
    };
  };
}
