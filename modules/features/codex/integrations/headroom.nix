{
  flake.modules.user.codex-headroom = {
    config,
    helpers,
    lib,
    ...
  }: let
    inherit (config.local) features ai;
  in {
    config = lib.mkIf (helpers.featureEnabled "codex" features && features.codex-headroom.enable) {
      local.ai.clients.codex = {
        headroomAvailable = (ai.proxies.default.apiFamily or null) == "openai";
        retrieveHint = "`headroom_retrieve` by hash when the Headroom listener and recovery tool are active";
      };
    };
  };
}
