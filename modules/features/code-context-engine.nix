{
  flake.modules.user.code-context-engine = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.code-context-engine.enable {
      local.ai.capabilities.cce = true;
      home.packages = [pkgs.code-context-engine];
    };
  };
}
