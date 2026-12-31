{
  flake.modules.user.graphify = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.graphify.enable {
      local.ai.capabilities.graphify = true;
      home.packages = [pkgs.graphify];
    };
  };
}
