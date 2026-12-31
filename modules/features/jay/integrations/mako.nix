{
  flake.modules.user.jay = {
    config,
    helpers,
    lib,
    ...
  }: {
    config = lib.mkIf (config.local.features.jay.enable && helpers.featureEnabled "mako" config.local.features) {
      local.mako.jayCompat = true;
    };
  };
}
