{
  flake.modules.user.graphify = {
    config,
    lib,
    pkgs,
    ...
  }: let
    blast =
      if config.local.ai.capabilities.cce
      then pkgs.diff-blast
      else null;
  in {
    config = lib.mkIf config.local.features.graphify.enable {
      local.ai.capabilities.graphify = true;
      local.ai.tools.diffBlast = blast;
      home.packages = [pkgs.graphify] ++ lib.optional (blast != null) blast;
    };
  };
}
